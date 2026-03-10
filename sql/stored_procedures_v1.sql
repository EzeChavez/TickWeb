-- ============================================
-- STORED PROCEDURES ACTUALES (v1) - Tick.ar
-- Exportados desde Hostinger para versionamiento
-- ============================================

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `ObtenerReservas`()
BEGIN
   SELECT ra.id,
    ra.id_apart,
    es.nombre as Estado,
    es.id as Estado_id,
    ra.fecha_desde,
    ra.fecha_hasta,
    ra.costo_total,
    ra.pago,
    ra.debe,
    ra.comentario as Comentario,
    c.nombre AS Cliente,
    c.apellido AS apellido,
    c.telefono AS telefono,
    c.dni AS dni,
    c.correo AS correo,
    a.nombre AS Apart
    FROM reservas_aparts ra
    INNER JOIN clientes c ON ra.id_cliente = c.id
    INNER JOIN estados_reservas_aparts es ON ra.id_estado_reserva_apart = es.id
    INNER JOIN aparts a ON ra.id_apart = a.id
    WHERE es.id <> 2
    ORDER BY ra.fecha_desde, ra.id_apart;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `SPobtenerAlquileresVencidosConCliente`()
SELECT a.id,
    a.fecha_desde,
    a.fecha_hasta,
    a.costo_total,
    a.pago,
    a.debe,
    c.nombre,
    c.apellido,
    c.dni,
    c.telefono
    FROM alquileres_camping a
    JOIN clientes c ON a.id_cliente = c.id
    WHERE a.id_estado_alquiler_camping = 2
    AND a.fecha_hasta > CURDATE()$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `actualizarReserva`(IN `p_id` INT, IN `p_nombreApart` INT, IN `p_EstadoReservaApart` INT, IN `p_desde` DATE, IN `p_hasta` DATE, IN `p_total` INT, IN `p_pago` INT, IN `p_debe` INT, IN `p_comentario` TEXT)
BEGIN
    UPDATE reservas_aparts
    SET
        id_apart = p_nombreApart,
        id_estado_reserva_apart = p_EstadoReservaApart,
        fecha_desde = p_desde,
        fecha_hasta = p_hasta,
        costo_total = p_total,
        pago = p_pago,
        debe = p_debe,
        comentario = p_comentario
    WHERE id = p_id;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `actualizar_alquiler_camping`(IN `p_id` INT, IN `p_checkin` DATE, IN `p_checkout` DATE, IN `p_cantAdultos` INT, IN `p_cantNiños` INT, IN `p_cantCarpas` INT, IN `p_cantParcelas` INT, IN `p_costo_total` DECIMAL(8,2), IN `p_pago` DECIMAL(8,2), IN `p_debe` DECIMAL(8,2), IN `p_comentario` VARCHAR(900))
BEGIN
    UPDATE alquileres_camping
    SET
    	fecha_desde=p_checkin,
        fecha_hasta=p_checkout,
        cantAdultos = p_cantAdultos,
        cantNiños = p_cantNiños,
        cantCarpas = p_cantCarpas,
        cantParcelas = p_cantParcelas,
        costo_total = p_costo_total,
        pago = p_pago,
        debe = p_debe,
        comentario=p_comentario
    WHERE id = p_id;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `buscar_apartamentos_disponibles`(IN `checkin` DATE, IN `checkout` DATE)
SELECT DISTINCT a.id_apart
FROM reservas_aparts a
WHERE NOT EXISTS (
    SELECT 1
    FROM reservas_aparts ra
    WHERE ra.id_apart = a.id_apart
    AND ra.fecha_desde < checkout
    AND ra.fecha_hasta > checkin
    AND ra.id_estado_reserva_apart IN (1, 3, 4, 5)
)
AND a.id_apart <> 7$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `buscar_apartamentos_disponibles_admin`(IN `checkin` DATE, IN `checkout` DATE)
SELECT DISTINCT a.id_apart
FROM reservas_aparts a
WHERE NOT EXISTS (
    SELECT 1
    FROM reservas_aparts ra
    WHERE ra.id_apart = a.id_apart
    AND ra.fecha_desde < checkout
    AND ra.fecha_hasta > checkin
    AND ra.id_estado_reserva_apart IN (1, 3, 4, 5)
)$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `cant_alquileres_camping_HOY`()
SELECT COUNT(*) AS cantidad_alquileres
FROM alquileres_camping ac
WHERE
    CURDATE() >= ac.fecha_desde
    AND ac.id_estado_alquiler_camping = 2$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `nuevaReservaCliente`(IN `p_dniCliente` INT, IN `p_fechaDesde` DATE, IN `p_fechaHasta` DATE, IN `p_id_Apart` INT, IN `p_nombreCliente` VARCHAR(255), IN `p_telefono` BIGINT(20), IN `p_correo` VARCHAR(250), IN `p_Total` INT)
    SQL SECURITY INVOKER
BEGIN
    DECLARE cliente_id INT;
    IF EXISTS (SELECT * FROM clientes WHERE dni = p_dniCliente) THEN
        UPDATE clientes
        SET nombre = p_nombreCliente,
            telefono = p_telefono,
            correo = p_correo
        WHERE dni = p_dniCliente;
        SELECT id INTO cliente_id FROM clientes WHERE dni = p_dniCliente;
    ELSE
        INSERT INTO clientes (dni, nombre,telefono, correo, estado_cliente)
        VALUES (p_dniCliente, p_nombreCliente, p_telefono, p_correo,1);
        SELECT LAST_INSERT_ID() INTO cliente_id;
    END IF;
    INSERT INTO reservas_aparts (id_apart, id_cliente, fecha_desde, fecha_hasta, costo_total, id_estado_reserva_apart,id_estado_apart ,comentario)
    VALUES (p_id_Apart, cliente_id, p_fechaDesde, p_fechaHasta, p_Total, 3,1, "Reserva echa por el cliente");
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtenerAlquileresCamping`()
BEGIN
    SELECT ac.id,
    c.nombre AS Cliente,
    c.apellido AS apellido,
    c.telefono AS telefono,
    c.dni AS dni,
    c.correo AS correo,
    ac.fecha_desde,
    ac.fecha_hasta,
    ac.costo_total,
    ac.pago,
    ac.debe,
    ac.cantAdultos,
    ac.cantNiños,
    ac.cantCarpas,
    ac.cantParcelas,
    ac.comentario,
    ac.id_estado_alquiler_camping
    FROM alquileres_camping ac
    INNER JOIN clientes c ON ac.id_cliente = c.id
     WHERE ac.id_estado_alquiler_camping IN(1,2);
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtenerDatosMensualesTotales`(IN `fecha_desde_param` DATE, IN `fecha_hasta_param` DATE)
BEGIN
    DECLARE fecha_actual DATE;
    DECLARE mes_anio_actual VARCHAR(255);
    SET lc_time_names = 'es_ES';

    CREATE TEMPORARY TABLE IF NOT EXISTS tmp_datos_mensuales (
        mes_anio VARCHAR(255),
        total_aparts DECIMAL(10, 2),
        total_camping DECIMAL(10, 2)
    );
    SET fecha_actual = fecha_desde_param;
    WHILE fecha_actual <= fecha_hasta_param DO
        SET mes_anio_actual = DATE_FORMAT(fecha_actual, '%M %Y');
        INSERT INTO tmp_datos_mensuales (mes_anio) VALUES (mes_anio_actual);
        UPDATE tmp_datos_mensuales
        SET total_aparts = (
            SELECT COALESCE(SUM(costo_total), 0)
            FROM reservas_aparts
            WHERE DATE_FORMAT(fecha_desde, '%M %Y') = mes_anio_actual
              AND fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
              AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param
        )
        WHERE mes_anio = mes_anio_actual;
        UPDATE tmp_datos_mensuales
        SET total_camping = (
            SELECT COALESCE(SUM(costo_total), 0)
            FROM alquileres_camping
            WHERE DATE_FORMAT(fecha_desde, '%M %Y') = mes_anio_actual
              AND fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
              AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param
              AND id_estado_alquiler_camping = 3
        )
        WHERE mes_anio = mes_anio_actual;
        SET fecha_actual = DATE_ADD(LAST_DAY(fecha_actual), INTERVAL 1 DAY);
    END WHILE;
    SELECT * FROM tmp_datos_mensuales;
    DROP TEMPORARY TABLE IF EXISTS tmp_datos_mensuales;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtenerIngresosTotalesPorAlojamiento`(IN `fecha_desde_param` DATE, IN `fecha_hasta_param` DATE)
BEGIN
    DECLARE total_aparts DECIMAL(10, 2) DEFAULT 0;
    DECLARE total_camping DECIMAL(10, 2) DEFAULT 0;
    SELECT COALESCE(SUM(costo_total), 0) INTO total_aparts
    FROM reservas_aparts
    WHERE fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
      AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param;
    SELECT COALESCE(SUM(costo_total), 0) INTO total_camping
    FROM alquileres_camping
    WHERE fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
      AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param
      AND id_estado_alquiler_camping = 3;
    SELECT total_aparts, total_camping;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_apartamentos_disponibles_admin`(IN `checkin` DATE, IN `checkout` DATE, IN `id_reserva` INT)
BEGIN
    SELECT DISTINCT a.id_apart
    FROM reservas_aparts a
    WHERE NOT EXISTS (
        SELECT 1
        FROM reservas_aparts ra
        WHERE ra.id_apart = a.id_apart
        AND ra.fecha_desde < checkout
        AND ra.fecha_hasta > checkin
        AND ra.id_estado_reserva_apart IN (1, 3, 4, 5)
        AND ra.id <> id_reserva
    );
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_aparts_libres`()
BEGIN
    DECLARE fecha_actual DATE;
    DECLARE fecha_final DATE;
    DECLARE apart INT;
    SET fecha_actual = CURDATE();
    SET fecha_final = DATE_ADD(fecha_actual, INTERVAL 4 MONTH);
    CREATE TEMPORARY TABLE tmp_aparts_libres (
        fecha DATE,
        id_apart INT
    );
    WHILE fecha_actual <= fecha_final DO
        SET apart = 1;
        WHILE apart <= 7 DO
            IF NOT EXISTS (
                SELECT id
                FROM reservas_aparts
                WHERE fecha_desde <= fecha_actual AND fecha_hasta > fecha_actual AND id_apart = apart  AND id_estado_reserva_apart <> 2
            ) THEN
                INSERT INTO tmp_aparts_libres (fecha, id_apart) VALUES (fecha_actual, apart);
            END IF;
            SET apart = apart + 1;
        END WHILE;
        SET fecha_actual = DATE_ADD(fecha_actual, INTERVAL 1 DAY);
    END WHILE;
    SELECT * FROM tmp_aparts_libres;
    DROP TEMPORARY TABLE IF EXISTS tmp_aparts_libres;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_aparts_ocupados_HOY`()
SELECT
    ac.id_apart
FROM reservas_aparts ac
WHERE
    CURDATE() >= ac.fecha_desde AND  CURDATE() < ac.fecha_hasta
    AND ac.id_estado_reserva_apart IN (4,5)$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_entradas_salidas_aparts`()
SELECT
  c.nombre AS cliente,
  c.apellido AS apellido,
  'se retira hoy' AS estado,
  a.id_apart AS id_apartamento,
   a.debe
FROM reservas_aparts a
LEFT JOIN clientes c ON a.id_cliente = c.id
WHERE a.fecha_hasta = CURRENT_DATE() AND a.id_estado_reserva_apart IN (3,4)
UNION ALL
SELECT
  c.nombre AS cliente,
  c.apellido AS apellido,
  'se retira mañana' AS estado,
  a.id_apart AS id_apartamento,
 a.debe
FROM reservas_aparts a
LEFT JOIN clientes c ON a.id_cliente = c.id
WHERE a.fecha_hasta = CURRENT_DATE() + 1 AND a.id_estado_reserva_apart IN(3,4)
UNION ALL
SELECT
  c.nombre AS cliente,
  c.apellido AS apellido,
  'ingresa hoy' AS estado,
  a.id_apart AS id_apartamento,
  '' AS debe
FROM reservas_aparts a
LEFT JOIN clientes c ON a.id_cliente = c.id
WHERE a.fecha_desde = CURRENT_DATE() AND a.id_estado_reserva_apart IN(3,4)
UNION ALL
SELECT
  c.nombre AS cliente,
  c.apellido AS apellido,
  'ingresa mañana' AS estado,
  a.id_apart AS id_apartamento,
    '' AS debe
FROM reservas_aparts a
LEFT JOIN clientes c ON a.id_cliente = c.id
WHERE a.fecha_desde = CURRENT_DATE() + 1 AND a.id_estado_reserva_apart IN(3,4)$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_gastos_totales`(IN `fecha_desde_param` DATE, IN `fecha_hasta_param` DATE)
BEGIN
        DECLARE gastos_total DECIMAL(10,2);
        SELECT SUM(monto)
        INTO gastos_total
        FROM costosgenerales
        WHERE fecha BETWEEN fecha_desde_param AND fecha_hasta_param;
        SELECT gastos_total;
    END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_ingresos_totales`(IN `fecha_desde_param` DATE, IN `fecha_hasta_param` DATE)
BEGIN
    DECLARE ingresos_total DECIMAL(10, 2);
    SELECT SUM(costo_total) INTO ingresos_total
    FROM (
      SELECT costo_total
      FROM reservas_aparts
      WHERE id_estado_reserva_apart IN (4, 5)
        AND fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
        AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param
      UNION ALL
      SELECT costo_total
      FROM alquileres_camping
      WHERE id_estado_alquiler_camping = 3
        AND fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
        AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param
    ) AS subquery;
    SELECT ingresos_total;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_ingresos_totales_combinados`(IN `fecha_desde_param` DATE, IN `fecha_hasta_param` DATE)
BEGIN
    SET lc_time_names = 'es_ES';
    CREATE TEMPORARY TABLE IF NOT EXISTS tmp_meses (
        mes_anio VARCHAR(255)
    );
    SET @fecha_actual := fecha_desde_param;
    WHILE @fecha_actual <= fecha_hasta_param DO
        INSERT INTO tmp_meses (mes_anio) VALUES (DATE_FORMAT(@fecha_actual, '%M %Y'));
        SET @fecha_actual := DATE_ADD(@fecha_actual, INTERVAL 1 MONTH);
    END WHILE;
    SELECT
        m.mes_anio,
        COALESCE(SUM(c.costo_total_combinado), 0) AS costo_total_combinado
    FROM
        tmp_meses m
    LEFT JOIN (
        SELECT
            DATE_FORMAT(fecha_desde, '%M %Y') AS mes_anio,
            COALESCE(SUM(costo_total), 0) AS costo_total_combinado
        FROM
            reservas_aparts
        WHERE
            id_estado_reserva_apart IN (4, 5)
            AND fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
            AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param
        GROUP BY
            DATE_FORMAT(fecha_desde, '%M %Y')
        UNION ALL
        SELECT
            DATE_FORMAT(fecha_desde, '%M %Y') AS mes_anio,
            COALESCE(SUM(costo_total), 0) AS costo_total_combinado
        FROM
            alquileres_camping
        WHERE
            id_estado_alquiler_camping = 3
            AND fecha_desde BETWEEN fecha_desde_param AND fecha_hasta_param
            AND fecha_hasta BETWEEN fecha_desde_param AND fecha_hasta_param
        GROUP BY
            DATE_FORMAT(fecha_desde, '%M %Y')
    ) c ON m.mes_anio = c.mes_anio OR c.mes_anio IS NULL
    GROUP BY
        m.mes_anio;
    DROP TEMPORARY TABLE IF EXISTS tmp_meses;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_ocupacion_diaria_aparts_camping`(IN `fecha_desde_param` DATE, IN `fecha_hasta_param` DATE)
BEGIN
    DECLARE fecha_actual DATE;
    CREATE TEMPORARY TABLE IF NOT EXISTS tmp_ocupacion (
        fecha DATE,
        ocupacion_aparts DECIMAL(5, 2),
        ocupacion_camping DECIMAL(5, 2)
    );
    SET fecha_actual = fecha_desde_param;
    WHILE fecha_actual <= fecha_hasta_param DO
        INSERT INTO tmp_ocupacion (fecha) VALUES (fecha_actual);
        UPDATE tmp_ocupacion
        SET ocupacion_aparts = (
            SELECT COALESCE(SUM(DATEDIFF(LEAST(fecha_hasta, fecha_hasta_param), GREATEST(fecha_desde, fecha_desde_param))), 0)
            FROM reservas_aparts
            WHERE fecha_desde <= fecha_actual AND fecha_hasta >= fecha_actual
        ),
        ocupacion_camping = (
            SELECT COALESCE(COUNT(*), 0)
            FROM alquileres_camping
            WHERE fecha_desde <= fecha_actual AND fecha_hasta >= fecha_actual
            AND id_estado_alquiler_camping = 3
        )
        WHERE fecha = fecha_actual;
        SET fecha_actual = DATE_ADD(fecha_actual, INTERVAL 1 DAY);
    END WHILE;
    SELECT * FROM tmp_ocupacion;
    DROP TEMPORARY TABLE IF EXISTS tmp_ocupacion;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `obtener_salidas_camping`()
SELECT
  c.nombre AS cliente,
  c.apellido AS apellido,
  CASE
    WHEN a.fecha_hasta = CURRENT_DATE() THEN 'hoy'
    WHEN a.fecha_hasta = CURRENT_DATE() + 1 THEN 'mañana'
    ELSE 'Otro'
  END AS fecha_salida,
  a.debe AS saldo
FROM alquileres_camping a
INNER JOIN clientes c ON a.id_cliente = c.id
WHERE (a.id_estado_alquiler_camping = 2 AND a.fecha_hasta = CURRENT_DATE()) OR A.fecha_hasta = CURRENT_DATE() + 1$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `spObtenerHistoricoCamping`()
BEGIN
    SELECT ac.id,
    c.nombre AS Cliente,
    c.apellido AS apellido,
    c.telefono AS telefono,
    c.dni AS dni,
    c.correo AS correo,
    ac.fecha_desde,
    ac.fecha_hasta,
    DATEDIFF(ac.fecha_hasta, CURDATE()),
    ac.costo_total,
    ac.pago,
    ac.debe,
    ac.cantAdultos,
    ac.cantNiños,
    ac.cantCarpas,
    ac.cantParcelas,
    ac.comentario,
    ac.id_estado_alquiler_camping,
    eac.nombre AS estadoAlquiler
    FROM alquileres_camping ac
    INNER JOIN clientes c ON ac.id_cliente = c.id
    INNER JOIN estados_alquiler_camping eac ON ac.id_estado_alquiler_camping = eac.id
     WHERE ac.id_estado_alquiler_camping IN(3,4)
     AND DATEDIFF(ac.fecha_hasta, CURDATE()) >= -30
     ORDER BY ac.id DESC;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `spObtenerMovimientosAparts`(IN `fechaParametro` DATE)
SELECT ra.id,
           fechaParametro,
           ra.id_apart,
           ra.fecha_desde,
           ra.fecha_hasta,
           ra.costo_total,
           ra.pago,
           ra.debe,
           ra.comentario,
           ra.id_estado_reserva_apart,
           c.nombre,
           c.apellido,
           c.dni,
           c.telefono,
           c.domicilio,
           c.correo,
           c.patente,
           a.nombre AS apart_nombre
    FROM reservas_aparts ra
    JOIN clientes c ON ra.id_cliente = c.id
    JOIN aparts a ON ra.id_apart = a.id
    WHERE ((ra.fecha_desde <= fechaParametro AND ra.fecha_hasta >= fechaParametro)
        OR (ra.fecha_hasta >= fechaParametro AND ra.fecha_hasta < fechaParametro + INTERVAL 2 DAY)
        OR (ra.fecha_desde <= fechaParametro + INTERVAL 1 DAY AND ra.fecha_hasta >= fechaParametro + INTERVAL 1 DAY))
        AND ra.id_estado_reserva_apart IN (4, 5)
    ORDER BY (fecha_hasta = fechaParametro AND debe > 0) DESC,
             (fecha_hasta = fechaParametro + INTERVAL 1 DAY AND debe > 0) DESC,
             (fecha_desde = fechaParametro + INTERVAL 1 DAY) DESC,
             (fecha_hasta = fechaParametro AND debe = 0) DESC,
             (fecha_hasta = fechaParametro + INTERVAL 1 DAY AND debe = 0) DESC$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `spObtenerMovimientosCamping`(IN `fecha_parametro` DATE)
BEGIN
    SELECT
        c.nombre,
        c.apellido,
        c.dni,
        c.telefono,
        c.correo,
        ac.id AS id_alquiler,
        ac.fecha_desde,
        ac.fecha_hasta,
        ac.cantAdultos,
        ac.cantNiños,
        ac.cantCarpas,
        ac.cantParcelas,
        ac.costo_total AS costoTotal,
        ac.pago,
        ac.debe,
        ac.comentario,
        fecha_parametro,
        p.precioDia,
        p.precioAdulto,
        p.precioNiño,
        p.precioCarpa,
        p.precioParcela
    FROM
        clientes c
    JOIN
        alquileres_camping ac ON c.id = ac.id_cliente
    JOIN
        precioscamping p ON 1=1
    WHERE
        (ac.fecha_hasta <= DATE_ADD(fecha_parametro, INTERVAL 1 DAY))
        AND ac.id_estado_alquiler_camping = 2;
END$$
DELIMITER ;

DELIMITER $$
CREATE DEFINER=`u798936631_Argentina`@`127.0.0.1` PROCEDURE `spRecuperarActualizarAlquilerCamping`(IN `p_id` INT, IN `p_checkin` DATE, IN `p_checkout` DATE, IN `p_cantAdultos` INT, IN `p_cantNiños` INT, IN `p_cantCarpas` INT, IN `p_cantParcelas` INT, IN `p_costo_total` DECIMAL(8,2), IN `p_pago` DECIMAL(8,2), IN `p_debe` DECIMAL(8,2), IN `p_comentario` VARCHAR(900))
BEGIN
    UPDATE alquileres_camping
    SET
    	fecha_desde=p_checkin,
        fecha_hasta=p_checkout,
        id_estado_alquiler_camping =2,
        cantAdultos = p_cantAdultos,
        cantNiños = p_cantNiños,
        cantCarpas = p_cantCarpas,
        cantParcelas = p_cantParcelas,
        costo_total = p_costo_total,
        pago = p_pago,
        debe = p_debe,
        comentario=p_comentario
    WHERE id = p_id;
END$$
DELIMITER ;
