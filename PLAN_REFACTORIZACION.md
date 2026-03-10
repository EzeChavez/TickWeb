# Plan de Refactorizacion - Tick.ar

## Indice
1. [Diagnostico del Estado Actual](#1-diagnostico-del-estado-actual)
2. [Arquitectura Objetivo](#2-arquitectura-objetivo)
3. [Diseño de Base de Datos Nueva](#3-diseño-de-base-de-datos-nueva)
4. [Estructura del Proyecto](#4-estructura-del-proyecto)
5. [Fases de Implementacion](#5-fases-de-implementacion)
6. [Migracion de Datos](#6-migracion-de-datos)
7. [Stored Procedures Nuevos](#7-stored-procedures-nuevos)
8. [API REST - Endpoints](#8-api-rest---endpoints)
9. [Frontend - Arquitectura](#9-frontend---arquitectura)
10. [Seguridad](#10-seguridad)
11. [Despliegue en Hostinger](#11-despliegue-en-hostinger)

---

## 1. Diagnostico del Estado Actual

### 1.1 Problemas Identificados

**Arquitectura:**
- No hay separacion backend/frontend. Todo es HTML estatico con JS inline
- Los stored procedures revelan un backend PHP que NO esta en el repositorio
- La logica de negocio esta dividida entre SPs en MySQL y codigo PHP no versionado
- El frontend del repositorio (reservar.html, login.html) NO es el que usa la app real en produccion

**Base de Datos:**
- Tablas separadas para cada tipo de alojamiento (`reservas_aparts`, `alquileres_camping`) — no escala
- 7 aparts hardcodeados (SP `obtener_aparts_libres` tiene `apart <= 7`)
- Apart 7 excluido del buscador de clientes (hardcoded en SP `buscar_apartamentos_disponibles`)
- Precios de camping en tabla singular (`precioscamping` con `JOIN ON 1=1`) — un solo registro de precios
- No hay tabla de usuarios/propietarios — todo pertenece a un solo dueño
- No hay tabla de tipos de alojamiento generica
- Estados duplicados en tablas separadas (`estados_reservas_aparts`, `estados_alquiler_camping`)

**Stored Procedures:**
- Logica de negocio duplicada entre aparts y camping (reportes, movimientos, etc.)
- Tablas temporales con iteracion dia por dia (performance pobre en rangos grandes)
- Hardcodeo de IDs de estados (1,2,3,4,5) sin constantes nombradas
- SP `obtener_aparts_libres` itera 7 aparts fijos — no soporta agregar mas
- Reportes financieros separados por tipo que luego se combinan manualmente

**Seguridad:**
- No hay autenticacion en el repositorio
- Passwords probablemente en texto plano o hash debil
- No hay control de acceso por propietario
- No hay CSRF, rate limiting, ni validacion de entrada

### 1.2 Esquema de BD Actual (inferido de SPs)

```
clientes (id, nombre, apellido, telefono, dni, correo, domicilio, patente, estado_cliente)
aparts (id, nombre)
reservas_aparts (id, id_apart, id_cliente, fecha_desde, fecha_hasta, costo_total, pago, debe, comentario, id_estado_reserva_apart, id_estado_apart)
estados_reservas_aparts (id, nombre)
alquileres_camping (id, id_cliente, fecha_desde, fecha_hasta, costo_total, pago, debe, cantAdultos, cantNiños, cantCarpas, cantParcelas, comentario, id_estado_alquiler_camping)
estados_alquiler_camping (id, nombre)
costosgenerales (id, monto, fecha)
precioscamping (precioDia, precioAdulto, precioNiño, precioCarpa, precioParcela)
```

### 1.3 Logica de Estados Actual (inferida)

**Reservas Aparts:**
| ID | Estado (probable) | Descripcion |
|----|-------------------|-------------|
| 1  | Pendiente         | Reserva creada, sin confirmar |
| 2  | Cancelada         | Reserva cancelada (excluida de la mayoria de queries) |
| 3  | Confirmada        | Reserva confirmada por admin |
| 4  | Check-in          | Huesped presente en el apart |
| 5  | Check-out         | Huesped se retiro, reserva finalizada |

**Alquileres Camping:**
| ID | Estado (probable) | Descripcion |
|----|-------------------|-------------|
| 1  | Pendiente/Reservado | Alquiler creado |
| 2  | Activo/Check-in   | Huesped presente en camping |
| 3  | Finalizado        | Alquiler completado (usado en reportes de ingresos) |
| 4  | Cancelado         | Alquiler cancelado |

---

## 2. Arquitectura Objetivo

### 2.1 Principio General

```
┌─────────────────────────────────────────────────────────┐
│                    HOSTINGER COMPARTIDO                  │
│                                                         │
│  public_html/                                           │
│  ├── api/            ← Backend PHP (API REST JSON)      │
│  │   ├── index.php   ← Router principal                 │
│  │   ├── .htaccess   ← Rewrite rules                   │
│  │   └── ...                                            │
│  │                                                      │
│  ├── app/            ← Frontend estatico (HTML/CSS/JS)  │
│  │   ├── index.html  ← SPA entry point                 │
│  │   ├── css/                                           │
│  │   ├── js/                                            │
│  │   └── assets/                                        │
│  │                                                      │
│  └── index.html      ← Landing page publica             │
│                                                         │
│  MySQL Database ← Stored Procedures + Tablas            │
└─────────────────────────────────────────────────────────┘
         │
         │  JSON API (misma URL base)
         │
    ┌────┴────┐        ┌──────────────┐
    │ Browser │        │ App Movil    │
    │ (Front) │        │ (Futuro)     │
    └─────────┘        └──────────────┘
```

### 2.2 Decisiones de Arquitectura

| Decision | Eleccion | Justificacion |
|----------|----------|---------------|
| Backend | PHP nativo (sin framework) | Compatible con Hostinger compartido, sin dependencias externas, sin Composer necesario |
| Frontend | HTML/CSS/JS vanilla + fetch API | No requiere build step, no requiere VPS, carga rapida |
| CSS | Bootstrap 5 | Ya se usaba parcialmente, buena base responsive |
| BD | MySQL con SPs | Ya existe la infraestructura, SPs centralizan logica |
| Auth | JWT con cookies HttpOnly | Stateless, compatible con API REST, seguro |
| Routing API | .htaccess + router PHP | Hostinger soporta mod_rewrite |

### 2.3 Principios de Diseño

1. **Separacion de responsabilidades**: Backend = API JSON pura. Frontend = consumidor de API
2. **Modelo generico de alojamientos**: UNA tabla de reservas para TODOS los tipos
3. **Multi-tenant**: Cada propietario ve solo sus datos
4. **Extensible**: Nuevos tipos de alojamiento sin cambiar codigo
5. **API-first**: El frontend movil futuro consume la misma API
6. **Sin build step**: El frontend se deploya copiando archivos

---

## 3. Diseño de Base de Datos Nueva

### 3.1 Diagrama Entidad-Relacion

```
propietarios (owners)
    │
    ├── 1:N → tipos_alojamiento (accommodation_types)
    │              │
    │              ├── 1:N → unidades_alojamiento (accommodation_units)
    │              │              │
    │              │              └── 1:N → reservas (reservations)
    │              │                          │
    │              │                          └── N:1 → clientes (clients)
    │              │
    │              └── 1:N → campos_tipo (type_custom_fields)
    │
    ├── 1:N → vistas (views/layouts)
    │
    ├── 1:N → precios (pricing rules)
    │
    ├── 1:N → costos_generales (expenses)
    │
    └── 1:N → usuarios (admin users)

estados_reserva (reservation_states) ← tabla global
```

### 3.2 Tablas Detalladas

```sql
-- ============================================
-- PROPIETARIOS (Multi-tenant)
-- ============================================
CREATE TABLE propietarios (
    id INT AUTO_INCREMENT PRIMARY KEY,
    nombre VARCHAR(255) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    telefono VARCHAR(50),
    direccion TEXT,
    logo_url VARCHAR(500),
    slug VARCHAR(100) NOT NULL UNIQUE,  -- para URL: tick.ar/mi-complejo
    activo TINYINT(1) DEFAULT 1,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

-- ============================================
-- USUARIOS (Login de administracion)
-- ============================================
CREATE TABLE usuarios (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_propietario INT NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    nombre VARCHAR(255) NOT NULL,
    rol ENUM('superadmin', 'admin', 'operador', 'recepcion') NOT NULL DEFAULT 'operador',
    activo TINYINT(1) DEFAULT 1,
    ultimo_login TIMESTAMP NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (id_propietario) REFERENCES propietarios(id)
);

-- ============================================
-- TIPOS DE ALOJAMIENTO (Dinamico - el usuario crea los suyos)
-- ============================================
CREATE TABLE tipos_alojamiento (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_propietario INT NOT NULL,
    nombre VARCHAR(100) NOT NULL,          -- "Apart", "Cabaña", "Camping", "Habitacion", etc.
    descripcion TEXT,
    icono VARCHAR(50),                     -- nombre del icono (ej: "house", "tent", "bed")
    usa_personas TINYINT(1) DEFAULT 1,     -- si trackea cantidad de personas
    usa_parcelas TINYINT(1) DEFAULT 0,     -- campos especificos tipo camping
    usa_carpas TINYINT(1) DEFAULT 0,
    usa_adultos_ninos TINYINT(1) DEFAULT 0,
    color VARCHAR(7) DEFAULT '#3498db',    -- color para el calendario
    orden INT DEFAULT 0,                   -- orden de visualizacion
    activo TINYINT(1) DEFAULT 1,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (id_propietario) REFERENCES propietarios(id),
    UNIQUE KEY uk_tipo_propietario (id_propietario, nombre)
);

-- ============================================
-- CAMPOS PERSONALIZADOS POR TIPO
-- (permite al propietario agregar campos extras)
-- ============================================
CREATE TABLE campos_tipo (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_tipo_alojamiento INT NOT NULL,
    nombre_campo VARCHAR(100) NOT NULL,    -- "Cantidad de camas", "Tiene WiFi", etc.
    tipo_dato ENUM('texto', 'numero', 'booleano', 'decimal') NOT NULL DEFAULT 'texto',
    requerido TINYINT(1) DEFAULT 0,
    orden INT DEFAULT 0,
    FOREIGN KEY (id_tipo_alojamiento) REFERENCES tipos_alojamiento(id) ON DELETE CASCADE
);

-- ============================================
-- UNIDADES DE ALOJAMIENTO (Cantidad dinamica)
-- ============================================
CREATE TABLE unidades_alojamiento (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_tipo_alojamiento INT NOT NULL,
    id_propietario INT NOT NULL,
    nombre VARCHAR(100) NOT NULL,          -- "Apart 1", "Cabaña Los Pinos", "Parcela A3"
    descripcion TEXT,
    capacidad_max INT DEFAULT 4,
    precio_base DECIMAL(10,2) NOT NULL DEFAULT 0,
    precio_persona_extra DECIMAL(10,2) DEFAULT 0,
    disponible_clientes TINYINT(1) DEFAULT 1,  -- si se muestra en reservas de clientes
    activo TINYINT(1) DEFAULT 1,
    orden INT DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (id_tipo_alojamiento) REFERENCES tipos_alojamiento(id),
    FOREIGN KEY (id_propietario) REFERENCES propietarios(id)
);

-- ============================================
-- VALORES DE CAMPOS PERSONALIZADOS POR UNIDAD
-- ============================================
CREATE TABLE valores_campos_unidad (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_unidad INT NOT NULL,
    id_campo_tipo INT NOT NULL,
    valor TEXT,
    FOREIGN KEY (id_unidad) REFERENCES unidades_alojamiento(id) ON DELETE CASCADE,
    FOREIGN KEY (id_campo_tipo) REFERENCES campos_tipo(id) ON DELETE CASCADE,
    UNIQUE KEY uk_unidad_campo (id_unidad, id_campo_tipo)
);

-- ============================================
-- CLIENTES
-- ============================================
CREATE TABLE clientes (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_propietario INT NOT NULL,
    dni VARCHAR(20),
    nombre VARCHAR(255) NOT NULL,
    apellido VARCHAR(255),
    telefono VARCHAR(50),
    correo VARCHAR(255),
    domicilio TEXT,
    patente VARCHAR(20),
    estado_cliente TINYINT(1) DEFAULT 1,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (id_propietario) REFERENCES propietarios(id),
    UNIQUE KEY uk_dni_propietario (id_propietario, dni)
);

-- ============================================
-- ESTADOS DE RESERVA (Globales, unificados)
-- ============================================
CREATE TABLE estados_reserva (
    id INT AUTO_INCREMENT PRIMARY KEY,
    nombre VARCHAR(50) NOT NULL,
    color VARCHAR(7) DEFAULT '#999999',
    es_activo TINYINT(1) DEFAULT 1,       -- si cuenta como "ocupando" la unidad
    es_final TINYINT(1) DEFAULT 0,        -- si es un estado terminal
    orden INT DEFAULT 0
);

-- Datos iniciales:
-- 1: Pendiente (activo, no final) - #f39c12
-- 2: Cancelada (no activo, final) - #e74c3c
-- 3: Confirmada (activo, no final) - #3498db
-- 4: Check-in (activo, no final) - #2ecc71
-- 5: Check-out (no activo, final) - #95a5a6
-- 6: No-show (no activo, final) - #e67e22

-- ============================================
-- RESERVAS (Tabla unificada para TODOS los tipos)
-- ============================================
CREATE TABLE reservas (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_propietario INT NOT NULL,
    id_unidad INT NOT NULL,
    id_cliente INT NOT NULL,
    id_estado INT NOT NULL DEFAULT 1,
    fecha_desde DATE NOT NULL,
    fecha_hasta DATE NOT NULL,
    costo_total DECIMAL(10,2) NOT NULL DEFAULT 0,
    pago DECIMAL(10,2) NOT NULL DEFAULT 0,
    debe DECIMAL(10,2) NOT NULL DEFAULT 0,
    comentario TEXT,
    -- Campos opcionales (para tipos que los necesiten, como camping)
    cant_adultos INT DEFAULT NULL,
    cant_ninos INT DEFAULT NULL,
    cant_carpas INT DEFAULT NULL,
    cant_parcelas INT DEFAULT NULL,
    -- Metadata
    creado_por INT NULL,                   -- id_usuario que creo la reserva (NULL = cliente)
    origen ENUM('admin', 'cliente', 'api') DEFAULT 'admin',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (id_propietario) REFERENCES propietarios(id),
    FOREIGN KEY (id_unidad) REFERENCES unidades_alojamiento(id),
    FOREIGN KEY (id_cliente) REFERENCES clientes(id),
    FOREIGN KEY (id_estado) REFERENCES estados_reserva(id),
    FOREIGN KEY (creado_por) REFERENCES usuarios(id),
    INDEX idx_fechas (id_propietario, fecha_desde, fecha_hasta),
    INDEX idx_unidad_fechas (id_unidad, fecha_desde, fecha_hasta),
    INDEX idx_estado (id_estado)
);

-- ============================================
-- VALORES DE CAMPOS PERSONALIZADOS POR RESERVA
-- ============================================
CREATE TABLE valores_campos_reserva (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_reserva INT NOT NULL,
    id_campo_tipo INT NOT NULL,
    valor TEXT,
    FOREIGN KEY (id_reserva) REFERENCES reservas(id) ON DELETE CASCADE,
    FOREIGN KEY (id_campo_tipo) REFERENCES campos_tipo(id) ON DELETE CASCADE,
    UNIQUE KEY uk_reserva_campo (id_reserva, id_campo_tipo)
);

-- ============================================
-- PRECIOS (Reglas de precios por tipo/unidad)
-- ============================================
CREATE TABLE precios (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_propietario INT NOT NULL,
    id_tipo_alojamiento INT NULL,          -- NULL = aplica a todos los tipos
    id_unidad INT NULL,                    -- NULL = aplica a todas las unidades del tipo
    nombre VARCHAR(100) NOT NULL,          -- "Precio por adulto", "Precio por carpa", "Temporada alta"
    monto DECIMAL(10,2) NOT NULL,
    tipo_precio ENUM('por_noche', 'por_persona', 'por_adulto', 'por_nino', 'por_carpa', 'por_parcela', 'fijo') NOT NULL DEFAULT 'por_noche',
    fecha_desde DATE NULL,                 -- para temporadas (NULL = siempre)
    fecha_hasta DATE NULL,
    activo TINYINT(1) DEFAULT 1,
    FOREIGN KEY (id_propietario) REFERENCES propietarios(id),
    FOREIGN KEY (id_tipo_alojamiento) REFERENCES tipos_alojamiento(id) ON DELETE SET NULL,
    FOREIGN KEY (id_unidad) REFERENCES unidades_alojamiento(id) ON DELETE SET NULL
);

-- ============================================
-- COSTOS GENERALES (Gastos)
-- ============================================
CREATE TABLE costos_generales (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_propietario INT NOT NULL,
    descripcion VARCHAR(255) NOT NULL,
    monto DECIMAL(10,2) NOT NULL,
    fecha DATE NOT NULL,
    categoria VARCHAR(100),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (id_propietario) REFERENCES propietarios(id)
);

-- ============================================
-- VISTAS / LAYOUTS (Configuracion visual por propietario)
-- ============================================
CREATE TABLE vistas (
    id INT AUTO_INCREMENT PRIMARY KEY,
    nombre VARCHAR(100) NOT NULL,          -- "Calendario", "Lista", "Timeline", "Grilla"
    descripcion TEXT,
    componente VARCHAR(100) NOT NULL,      -- nombre del componente JS que renderiza
    activo TINYINT(1) DEFAULT 1
);

CREATE TABLE preferencias_vista (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_usuario INT NOT NULL,
    id_vista INT NOT NULL,
    es_default TINYINT(1) DEFAULT 0,
    configuracion JSON,                    -- config especifica (colores, filtros guardados, etc.)
    FOREIGN KEY (id_usuario) REFERENCES usuarios(id),
    FOREIGN KEY (id_vista) REFERENCES vistas(id),
    UNIQUE KEY uk_usuario_vista (id_usuario, id_vista)
);

-- ============================================
-- SESIONES (para JWT refresh tokens)
-- ============================================
CREATE TABLE sesiones (
    id INT AUTO_INCREMENT PRIMARY KEY,
    id_usuario INT NOT NULL,
    token_hash VARCHAR(255) NOT NULL,
    ip VARCHAR(45),
    user_agent VARCHAR(500),
    expira_en TIMESTAMP NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (id_usuario) REFERENCES usuarios(id) ON DELETE CASCADE,
    INDEX idx_token (token_hash),
    INDEX idx_expira (expira_en)
);
```

### 3.3 Comparativa: Esquema Actual vs Nuevo

| Concepto | BD Actual | BD Nueva |
|----------|-----------|----------|
| Tipos de alojamiento | 2 tablas fijas (aparts, camping) | 1 tabla `tipos_alojamiento` (dinamica, ilimitada) |
| Unidades | `aparts` (7 fijos) | `unidades_alojamiento` (N dinamico por tipo) |
| Reservas | 2 tablas (`reservas_aparts`, `alquileres_camping`) | 1 tabla `reservas` (unificada) |
| Estados | 2 tablas (`estados_reservas_aparts`, `estados_alquiler_camping`) | 1 tabla `estados_reserva` |
| Precios | `precioscamping` (1 registro) + precio fijo en aparts | `precios` (reglas flexibles por tipo/unidad/temporada) |
| Propietarios | No existe (1 solo dueño implicito) | `propietarios` (multi-tenant) |
| Usuarios | No existe (probable tabla oculta) | `usuarios` (con roles y pertenencia a propietario) |
| Campos extras | Hardcodeados (cantAdultos, cantCarpas...) | `campos_tipo` + `valores_campos_reserva` (dinamicos) |

---

## 4. Estructura del Proyecto

```
TickWeb/
├── public_html/                          # Raiz del servidor web
│   ├── index.html                        # Landing page publica
│   │
│   ├── api/                              # ===== BACKEND =====
│   │   ├── .htaccess                     # Rewrite: todas las rutas → index.php
│   │   ├── index.php                     # Router principal
│   │   ├── config/
│   │   │   ├── database.php              # Conexion PDO MySQL
│   │   │   ├── constants.php             # Estados, roles, etc.
│   │   │   └── cors.php                  # Headers CORS
│   │   ├── middleware/
│   │   │   ├── Auth.php                  # Verificacion JWT
│   │   │   ├── TenantScope.php           # Filtro por propietario
│   │   │   └── RoleCheck.php             # Verificacion de rol
│   │   ├── controllers/
│   │   │   ├── AuthController.php        # Login, registro, refresh token
│   │   │   ├── PropietarioController.php # CRUD propietarios
│   │   │   ├── TipoAlojamientoController.php
│   │   │   ├── UnidadController.php      # CRUD unidades
│   │   │   ├── ReservaController.php     # CRUD reservas + disponibilidad
│   │   │   ├── ClienteController.php     # CRUD clientes
│   │   │   ├── PrecioController.php      # Reglas de precios
│   │   │   ├── ReporteController.php     # Ingresos, ocupacion, gastos
│   │   │   ├── CostoController.php       # Gastos generales
│   │   │   ├── VistaController.php       # Preferencias de vista
│   │   │   └── DashboardController.php   # Datos del dashboard
│   │   ├── models/
│   │   │   ├── Database.php              # Clase PDO singleton
│   │   │   ├── Propietario.php
│   │   │   ├── Usuario.php
│   │   │   ├── TipoAlojamiento.php
│   │   │   ├── UnidadAlojamiento.php
│   │   │   ├── Reserva.php
│   │   │   ├── Cliente.php
│   │   │   ├── Precio.php
│   │   │   ├── CostoGeneral.php
│   │   │   └── EstadoReserva.php
│   │   ├── helpers/
│   │   │   ├── JWT.php                   # Generacion/verificacion JWT
│   │   │   ├── Response.php              # JSON responses estandarizadas
│   │   │   ├── Validator.php             # Validacion de inputs
│   │   │   └── DateHelper.php            # Utilidades de fechas
│   │   └── sql/
│   │       ├── schema.sql                # DDL completo
│   │       ├── seed.sql                  # Datos iniciales
│   │       ├── stored_procedures.sql     # SPs nuevos
│   │       └── migration_from_v1.sql     # Script de migracion
│   │
│   ├── app/                              # ===== FRONTEND ADMIN =====
│   │   ├── index.html                    # SPA - punto de entrada
│   │   ├── css/
│   │   │   ├── main.css                  # Estilos principales
│   │   │   ├── components.css            # Componentes reutilizables
│   │   │   ├── calendar.css              # Vista calendario
│   │   │   ├── dashboard.css             # Dashboard
│   │   │   └── responsive.css            # Media queries
│   │   ├── js/
│   │   │   ├── app.js                    # Inicializacion, router SPA
│   │   │   ├── api.js                    # Cliente HTTP (fetch wrapper)
│   │   │   ├── auth.js                   # Login/logout, gestion JWT
│   │   │   ├── state.js                  # Estado global simple
│   │   │   ├── router.js                 # Router SPA basado en hash
│   │   │   ├── components/
│   │   │   │   ├── header.js             # Navbar
│   │   │   │   ├── sidebar.js            # Menu lateral
│   │   │   │   ├── modal.js              # Modal reutilizable
│   │   │   │   ├── table.js              # Tabla con sort/filter
│   │   │   │   ├── form.js               # Generador de formularios
│   │   │   │   ├── toast.js              # Notificaciones
│   │   │   │   └── datepicker.js         # Selector de fechas
│   │   │   ├── pages/
│   │   │   │   ├── login.js              # Pagina de login
│   │   │   │   ├── dashboard.js          # Dashboard principal
│   │   │   │   ├── reservas.js           # Gestion de reservas
│   │   │   │   ├── calendario.js         # Vista calendario
│   │   │   │   ├── clientes.js           # Gestion de clientes
│   │   │   │   ├── alojamientos.js       # Tipos + unidades
│   │   │   │   ├── precios.js            # Reglas de precios
│   │   │   │   ├── reportes.js           # Reportes financieros
│   │   │   │   ├── gastos.js             # Costos generales
│   │   │   │   └── configuracion.js      # Config del propietario
│   │   │   └── views/
│   │   │       ├── calendar-view.js      # Renderizado calendario
│   │   │       ├── list-view.js          # Renderizado lista
│   │   │       ├── timeline-view.js      # Renderizado timeline
│   │   │       └── grid-view.js          # Renderizado grilla
│   │   └── assets/
│   │       ├── images/
│   │       └── icons/
│   │
│   ├── reservar/                         # ===== FRONTEND CLIENTE =====
│   │   ├── index.html                    # Pagina publica de reserva
│   │   ├── css/
│   │   │   └── reservar.css
│   │   └── js/
│   │       └── reservar.js               # Busqueda disponibilidad + reserva
│   │
│   ├── css/                              # CSS landing page
│   │   └── estilos.css
│   ├── imgs/                             # Imagenes landing
│   └── html/                             # Paginas estaticas (about, contact, etc.)
│
├── PLAN_REFACTORIZACION.md               # Este documento
└── README.md
```

---

## 5. Fases de Implementacion

### FASE 1: Fundacion del Backend (API Core)
**Objetivo**: Backend PHP funcional con autenticacion y CRUD basico

**Tareas:**
1. Crear estructura de carpetas `api/`
2. Implementar `Database.php` (conexion PDO con prepared statements)
3. Implementar `config/database.php`, `constants.php`, `cors.php`
4. Implementar `.htaccess` con rewrite rules
5. Implementar `index.php` (router con regex matching)
6. Implementar `helpers/Response.php` (respuestas JSON estandar)
7. Implementar `helpers/Validator.php` (sanitizacion y validacion)
8. Implementar `helpers/JWT.php` (generacion y verificacion)
9. Implementar middleware: `Auth.php`, `TenantScope.php`, `RoleCheck.php`
10. Implementar `AuthController.php` (login, logout, refresh)
11. Crear `schema.sql` con todas las tablas
12. Crear `seed.sql` con datos iniciales (estados, vistas, admin default)

### FASE 2: CRUD de Entidades Base
**Objetivo**: Poder crear propietarios, tipos de alojamiento y unidades

**Tareas:**
1. Implementar `PropietarioController.php` + modelo
2. Implementar `TipoAlojamientoController.php` + modelo (con campos personalizados)
3. Implementar `UnidadController.php` + modelo (con valores de campos)
4. Implementar `ClienteController.php` + modelo
5. Implementar `EstadoReserva` (listado)
6. Implementar `PrecioController.php` + modelo

### FASE 3: Sistema de Reservas
**Objetivo**: Motor de reservas unificado con busqueda de disponibilidad

**Tareas:**
1. Implementar `ReservaController.php` + modelo
2. SP `buscar_unidades_disponibles(id_propietario, id_tipo, checkin, checkout)`
3. SP `obtener_reservas(id_propietario, filtros...)`
4. SP `obtener_movimientos(id_propietario, fecha)`
5. SP `obtener_entradas_salidas(id_propietario, fecha)`
6. Logica de calculo de precios (aplicando reglas de `precios`)
7. Endpoint de reserva publica (para clientes, sin auth de admin)

### FASE 4: Reportes y Dashboard
**Objetivo**: Reportes financieros y dashboard operativo

**Tareas:**
1. Implementar `DashboardController.php` (ocupacion hoy, entradas/salidas, alertas)
2. Implementar `ReporteController.php`:
   - Ingresos totales por rango de fechas
   - Ingresos por tipo de alojamiento
   - Ingresos mensuales combinados
   - Ocupacion diaria
3. Implementar `CostoController.php` (gastos)
4. SPs de reportes optimizados (sin tablas temporales con iteracion)

### FASE 5: Frontend Admin (SPA)
**Objetivo**: Interfaz de administracion completa

**Tareas:**
1. Implementar `router.js` (SPA hash-based routing)
2. Implementar `api.js` (fetch wrapper con JWT auto-refresh)
3. Implementar `auth.js` (login, guard de rutas protegidas)
4. Implementar `state.js` (estado global reactivo simple)
5. Componentes base: `header.js`, `sidebar.js`, `modal.js`, `table.js`, `toast.js`
6. Pagina: `login.js`
7. Pagina: `dashboard.js` (metricas, accesos rapidos, alertas)
8. Pagina: `reservas.js` (CRUD completo, busqueda, filtros)
9. Pagina: `calendario.js` (vista calendario interactiva)
10. Pagina: `clientes.js` (CRUD, historial)
11. Pagina: `alojamientos.js` (tipos + unidades, campos personalizados)
12. Pagina: `precios.js` (reglas de precios)
13. Pagina: `reportes.js` (graficos con Chart.js o similar)
14. Pagina: `gastos.js` (costos generales)
15. Pagina: `configuracion.js` (datos del propietario, preferencias)

### FASE 6: Vistas Multiples
**Objetivo**: El usuario elige como ver sus reservas

**Tareas:**
1. Implementar `calendar-view.js` (calendario tipo booking, drag & drop)
2. Implementar `list-view.js` (tabla con filtros avanzados)
3. Implementar `timeline-view.js` (linea de tiempo horizontal por unidad)
4. Implementar `grid-view.js` (grilla de unidades con estado)
5. Selector de vista en la UI
6. Guardar preferencia por usuario

### FASE 7: Frontend Cliente (Reservas Publicas)
**Objetivo**: Clientes pueden reservar sin estar logueados como admin

**Tareas:**
1. Pagina publica de reservas por propietario (`/reservar/?slug=mi-complejo`)
2. Busqueda de disponibilidad
3. Formulario de reserva con datos del cliente
4. Confirmacion y resumen

### FASE 8: Migracion de Datos
**Objetivo**: Migrar datos de la BD actual a la nueva

**Tareas:**
1. Script `migration_from_v1.sql`:
   - Crear propietario default con los datos actuales
   - Migrar `aparts` → `tipos_alojamiento` + `unidades_alojamiento`
   - Crear tipo "Camping" en `tipos_alojamiento`
   - Migrar `clientes` (agregar `id_propietario`)
   - Migrar `reservas_aparts` → `reservas`
   - Migrar `alquileres_camping` → `reservas`
   - Migrar `estados_reservas_aparts` + `estados_alquiler_camping` → `estados_reserva`
   - Migrar `costosgenerales` → `costos_generales`
   - Migrar `precioscamping` → `precios`
2. Validacion de integridad post-migracion

---

## 6. Migracion de Datos

### 6.1 Script de Migracion (Borrador)

```sql
-- Crear propietario default (el actual dueño)
INSERT INTO propietarios (nombre, email, slug)
VALUES ('Propietario Actual', 'eze_653@hotmail.com', 'tick-default');

SET @prop_id = LAST_INSERT_ID();

-- Crear usuario admin
INSERT INTO usuarios (id_propietario, email, password_hash, nombre, rol)
VALUES (@prop_id, 'admin@tick.ar', '[hash del password actual]', 'Admin', 'admin');

-- Migrar tipo "Apart"
INSERT INTO tipos_alojamiento (id_propietario, nombre, usa_personas)
VALUES (@prop_id, 'Apart', 1);
SET @tipo_apart = LAST_INSERT_ID();

-- Migrar tipo "Camping"
INSERT INTO tipos_alojamiento (id_propietario, nombre, usa_adultos_ninos, usa_carpas, usa_parcelas)
VALUES (@prop_id, 'Camping', 1, 1, 1);
SET @tipo_camping = LAST_INSERT_ID();

-- Migrar unidades de aparts (de tabla aparts actual)
INSERT INTO unidades_alojamiento (id_tipo_alojamiento, id_propietario, nombre, activo)
SELECT @tipo_apart, @prop_id, nombre, 1
FROM aparts_old;  -- tabla original renombrada

-- Migrar clientes
INSERT INTO clientes (id_propietario, dni, nombre, apellido, telefono, correo, domicilio, patente, estado_cliente)
SELECT @prop_id, dni, nombre, apellido, telefono, correo, domicilio, patente, estado_cliente
FROM clientes_old;

-- Migrar reservas de aparts
INSERT INTO reservas (id_propietario, id_unidad, id_cliente, id_estado, fecha_desde, fecha_hasta,
                      costo_total, pago, debe, comentario, origen)
SELECT @prop_id,
       (SELECT ua.id FROM unidades_alojamiento ua WHERE ua.nombre = a.nombre AND ua.id_tipo_alojamiento = @tipo_apart),
       (SELECT cn.id FROM clientes cn WHERE cn.dni = co.dni AND cn.id_propietario = @prop_id),
       ra.id_estado_reserva_apart,
       ra.fecha_desde, ra.fecha_hasta,
       ra.costo_total, ra.pago, ra.debe, ra.comentario, 'admin'
FROM reservas_aparts_old ra
JOIN aparts_old a ON ra.id_apart = a.id
JOIN clientes_old co ON ra.id_cliente = co.id;

-- Migrar alquileres de camping → reservas
-- (Se crea una unidad generica "Camping" ya que no habia unidades individuales)
INSERT INTO unidades_alojamiento (id_tipo_alojamiento, id_propietario, nombre)
VALUES (@tipo_camping, @prop_id, 'Camping General');
SET @unidad_camping = LAST_INSERT_ID();

INSERT INTO reservas (id_propietario, id_unidad, id_cliente, id_estado, fecha_desde, fecha_hasta,
                      costo_total, pago, debe, comentario, cant_adultos, cant_ninos, cant_carpas, cant_parcelas, origen)
SELECT @prop_id, @unidad_camping,
       (SELECT cn.id FROM clientes cn WHERE cn.dni = co.dni AND cn.id_propietario = @prop_id),
       CASE ac.id_estado_alquiler_camping
           WHEN 1 THEN 1  -- Pendiente
           WHEN 2 THEN 4  -- Activo → Check-in
           WHEN 3 THEN 5  -- Finalizado → Check-out
           WHEN 4 THEN 2  -- Cancelado
       END,
       ac.fecha_desde, ac.fecha_hasta,
       ac.costo_total, ac.pago, ac.debe, ac.comentario,
       ac.cantAdultos, ac.cantNiños, ac.cantCarpas, ac.cantParcelas, 'admin'
FROM alquileres_camping_old ac
JOIN clientes_old co ON ac.id_cliente = co.id;
```

---

## 7. Stored Procedures Nuevos

Los SPs nuevos seran genericos y multi-tenant:

```sql
-- Buscar unidades disponibles (reemplaza buscar_apartamentos_disponibles + admin)
CREATE PROCEDURE buscar_unidades_disponibles(
    IN p_id_propietario INT,
    IN p_id_tipo INT,           -- NULL = todos los tipos
    IN p_checkin DATE,
    IN p_checkout DATE,
    IN p_solo_publicas TINYINT  -- 1 = excluir unidades no disponibles para clientes
)

-- Obtener reservas con filtros (reemplaza ObtenerReservas + obtenerAlquileresCamping)
CREATE PROCEDURE obtener_reservas(
    IN p_id_propietario INT,
    IN p_id_tipo INT,           -- NULL = todos
    IN p_id_estado INT,         -- NULL = todos activos
    IN p_fecha_desde DATE,
    IN p_fecha_hasta DATE
)

-- Dashboard: movimientos del dia (reemplaza spObtenerMovimientosAparts + spObtenerMovimientosCamping)
CREATE PROCEDURE obtener_movimientos(
    IN p_id_propietario INT,
    IN p_fecha DATE
)

-- Reporte: ingresos por tipo y periodo (reemplaza multiples SPs de reportes)
CREATE PROCEDURE reporte_ingresos(
    IN p_id_propietario INT,
    IN p_fecha_desde DATE,
    IN p_fecha_hasta DATE,
    IN p_agrupacion ENUM('dia', 'mes', 'tipo')
)

-- Ocupacion: porcentaje por dia (reemplaza obtener_ocupacion_diaria... sin tabla temporal iterativa)
CREATE PROCEDURE reporte_ocupacion(
    IN p_id_propietario INT,
    IN p_fecha_desde DATE,
    IN p_fecha_hasta DATE
)

-- Nueva reserva con upsert de cliente (reemplaza nuevaReservaCliente)
CREATE PROCEDURE crear_reserva_cliente(
    IN p_id_propietario INT,
    IN p_id_unidad INT,
    IN p_dni VARCHAR(20),
    IN p_nombre VARCHAR(255),
    IN p_apellido VARCHAR(255),
    IN p_telefono VARCHAR(50),
    IN p_correo VARCHAR(255),
    IN p_fecha_desde DATE,
    IN p_fecha_hasta DATE,
    IN p_costo_total DECIMAL(10,2)
)
```

---

## 8. API REST - Endpoints

### 8.1 Autenticacion
```
POST   /api/auth/login              → { email, password } → { token, user }
POST   /api/auth/refresh            → { refresh_token } → { token }
POST   /api/auth/logout             → invalidar sesion
```

### 8.2 Propietarios
```
GET    /api/propietarios/:id        → datos del propietario autenticado
PUT    /api/propietarios/:id        → actualizar datos
```

### 8.3 Tipos de Alojamiento
```
GET    /api/tipos-alojamiento                → listar tipos del propietario
POST   /api/tipos-alojamiento                → crear nuevo tipo
GET    /api/tipos-alojamiento/:id            → detalle con campos personalizados
PUT    /api/tipos-alojamiento/:id            → actualizar
DELETE /api/tipos-alojamiento/:id            → desactivar
POST   /api/tipos-alojamiento/:id/campos     → agregar campo personalizado
PUT    /api/tipos-alojamiento/:id/campos/:cid → actualizar campo
DELETE /api/tipos-alojamiento/:id/campos/:cid → eliminar campo
```

### 8.4 Unidades
```
GET    /api/unidades                         → listar unidades (filtrable por tipo)
POST   /api/unidades                         → crear unidad
GET    /api/unidades/:id                     → detalle
PUT    /api/unidades/:id                     → actualizar
DELETE /api/unidades/:id                     → desactivar
GET    /api/unidades/disponibles?checkin=&checkout=&tipo= → disponibilidad
```

### 8.5 Reservas
```
GET    /api/reservas                         → listar (filtros: tipo, estado, fecha)
POST   /api/reservas                         → crear reserva
GET    /api/reservas/:id                     → detalle
PUT    /api/reservas/:id                     → actualizar
PUT    /api/reservas/:id/estado              → cambiar estado
DELETE /api/reservas/:id                     → cancelar
GET    /api/reservas/movimientos?fecha=      → movimientos del dia
GET    /api/reservas/entradas-salidas?fecha= → check-ins y check-outs
```

### 8.6 Clientes
```
GET    /api/clientes                         → listar (busqueda por DNI, nombre)
POST   /api/clientes                         → crear
GET    /api/clientes/:id                     → detalle + historial reservas
PUT    /api/clientes/:id                     → actualizar
GET    /api/clientes/buscar?dni=             → buscar por DNI
```

### 8.7 Precios
```
GET    /api/precios                          → listar reglas
POST   /api/precios                          → crear regla
PUT    /api/precios/:id                      → actualizar
DELETE /api/precios/:id                      → eliminar
POST   /api/precios/calcular                 → calcular precio de una reserva
```

### 8.8 Reportes
```
GET    /api/reportes/ingresos?desde=&hasta=&agrupacion=
GET    /api/reportes/ingresos-por-tipo?desde=&hasta=
GET    /api/reportes/ocupacion?desde=&hasta=
GET    /api/reportes/gastos?desde=&hasta=
GET    /api/reportes/balance?desde=&hasta=   → ingresos - gastos
```

### 8.9 Dashboard
```
GET    /api/dashboard                        → metricas del dia
GET    /api/dashboard/ocupacion-hoy          → unidades ocupadas/libres
GET    /api/dashboard/alertas                → deudas, salidas proximas
```

### 8.10 Costos Generales
```
GET    /api/costos                           → listar
POST   /api/costos                           → crear
PUT    /api/costos/:id                       → actualizar
DELETE /api/costos/:id                       → eliminar
```

### 8.11 Vistas y Preferencias
```
GET    /api/vistas                           → listar vistas disponibles
GET    /api/vistas/preferencias              → preferencias del usuario
PUT    /api/vistas/preferencias              → guardar preferencias
```

### 8.12 Publico (Sin autenticacion de admin)
```
GET    /api/public/:slug/tipos               → tipos de alojamiento del propietario
GET    /api/public/:slug/disponibilidad?checkin=&checkout=&tipo=
POST   /api/public/:slug/reservar            → crear reserva como cliente
```

---

## 9. Frontend - Arquitectura

### 9.1 SPA sin Build Step

El frontend sera una **Single Page Application (SPA)** que:
- No requiere Node.js, npm, ni proceso de build
- Se sirve como archivos estaticos desde Hostinger
- Usa ES6 modules nativos del navegador (`<script type="module">`)
- Routing basado en hash (`#/reservas`, `#/clientes`, etc.)
- Comunicacion con backend via `fetch()` + JSON

### 9.2 Router Hash-Based

```javascript
// router.js
const routes = {
    '/':            () => import('./pages/dashboard.js'),
    '/login':       () => import('./pages/login.js'),
    '/reservas':    () => import('./pages/reservas.js'),
    '/calendario':  () => import('./pages/calendario.js'),
    '/clientes':    () => import('./pages/clientes.js'),
    '/alojamientos':() => import('./pages/alojamientos.js'),
    '/precios':     () => import('./pages/precios.js'),
    '/reportes':    () => import('./pages/reportes.js'),
    '/gastos':      () => import('./pages/gastos.js'),
    '/config':      () => import('./pages/configuracion.js'),
};
```

### 9.3 API Client

```javascript
// api.js
class ApiClient {
    constructor(baseUrl) { this.baseUrl = baseUrl; }

    async request(method, path, body = null) {
        const token = localStorage.getItem('token');
        const res = await fetch(this.baseUrl + path, {
            method,
            headers: {
                'Content-Type': 'application/json',
                ...(token ? { 'Authorization': `Bearer ${token}` } : {})
            },
            body: body ? JSON.stringify(body) : null
        });
        if (res.status === 401) { /* auto-refresh o redirect login */ }
        return res.json();
    }

    get(path) { return this.request('GET', path); }
    post(path, body) { return this.request('POST', path, body); }
    put(path, body) { return this.request('PUT', path, body); }
    delete(path) { return this.request('DELETE', path); }
}
```

### 9.4 Vistas Seleccionables

El usuario puede elegir entre 4 formas de ver sus reservas:

1. **Calendario** (default): Grilla mensual tipo booking.com con barras de color por reserva
2. **Lista**: Tabla filtrable y ordenable con todas las reservas
3. **Timeline**: Linea de tiempo horizontal, cada fila es una unidad
4. **Grilla**: Vista de tarjetas con estado actual de cada unidad

Un selector en la barra superior permite cambiar entre vistas. La preferencia se guarda por usuario.

---

## 10. Seguridad

### 10.1 Autenticacion
- Passwords hasheados con `password_hash()` (bcrypt, PHP nativo)
- JWT con expiracion corta (15 min) + refresh token (7 dias)
- Refresh token almacenado en BD para poder invalidar
- Rate limiting en login (5 intentos / 15 min por IP)

### 10.2 Autorizacion
- Middleware `TenantScope`: TODA query filtra por `id_propietario` del usuario autenticado
- Middleware `RoleCheck`: Verifica que el rol del usuario permita la accion
- Endpoints publicos (`/api/public/`) no requieren auth pero solo exponen datos limitados

### 10.3 Validacion
- Prepared statements PDO en TODAS las queries (prevencion SQL injection)
- `htmlspecialchars()` en salidas (prevencion XSS)
- Validacion de tipos y rangos en el `Validator`
- CORS configurado para dominio especifico

### 10.4 Hosting
- `.htaccess` protege carpetas sensibles (`config/`, `middleware/`, etc.)
- Archivo `.env` o `config/database.php` fuera del git
- HTTPS obligatorio (Hostinger provee SSL gratuito)

---

## 11. Despliegue en Hostinger

### 11.1 Requisitos de Hostinger Compartido
- PHP 7.4+ (idealmente 8.x)
- MySQL 5.7+
- mod_rewrite habilitado
- Sin acceso SSH (solo FTP o File Manager)
- Sin Node.js, sin Docker, sin PM2

### 11.2 Estructura en Hostinger

```
public_html/
├── .htaccess          ← Redirecciones globales (HTTPS, etc.)
├── index.html         ← Landing
├── api/
│   ├── .htaccess      ← RewriteRule ^(.*)$ index.php [QSA,L]
│   └── ...            ← Todo el backend PHP
├── app/               ← Frontend admin (archivos estaticos)
├── reservar/          ← Frontend cliente (archivos estaticos)
├── css/
├── imgs/
└── html/
```

### 11.3 .htaccess del API

```apache
RewriteEngine On
RewriteCond %{REQUEST_FILENAME} !-f
RewriteCond %{REQUEST_FILENAME} !-d
RewriteRule ^(.*)$ index.php?url=$1 [QSA,L]

# Proteger archivos PHP internos
<FilesMatch "^(config|middleware|models|helpers|controllers)">
    Order Allow,Deny
    Deny from all
</FilesMatch>
```

### 11.4 Flujo de Deploy

1. Subir archivos via FTP o File Manager de Hostinger
2. Crear base de datos MySQL desde panel de Hostinger
3. Ejecutar `schema.sql` desde phpMyAdmin
4. Ejecutar `seed.sql` para datos iniciales
5. Configurar credenciales de BD en `api/config/database.php`
6. (Si hay datos existentes) Ejecutar `migration_from_v1.sql`
7. Verificar que la API responde en `tudominio.com/api/auth/login`
8. Verificar que el frontend carga en `tudominio.com/app/`

---

## Resumen de Mejoras Clave

| Funcionalidad | Antes | Despues |
|---------------|-------|---------|
| Tipos de alojamiento | 2 fijos (apart, camping) | Ilimitados, creados por el usuario |
| Unidades por tipo | 7 aparts fijos | Ilimitadas, dinamicas |
| Propietarios | 1 solo (implicito) | Multiples, cada uno con sus datos |
| Campos de reserva | Fijos por tipo | Personalizables por tipo |
| Vistas | 1 sola (tabla) | 4 vistas seleccionables |
| Precios | Fijo por noche / tabla camping | Reglas flexibles por tipo/unidad/temporada |
| Reportes | SPs con tablas temporales | SPs optimizados, graficos en frontend |
| Reserva publica | No funcional | Funcional, por slug del propietario |
| Backend | PHP no versionado + SPs | PHP versionado + API REST + SPs |
| Frontend | HTML estatico mezclado | SPA modular sin build step |
| Seguridad | Ninguna evidente | JWT, bcrypt, CORS, prepared statements |
| Preparado para movil | No | Si (misma API REST) |
