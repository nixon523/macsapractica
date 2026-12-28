-- ============================================================================
-- PARCHE 2026-12-22: Integridad de Ciclo Preventivo, Control por Actividad,
--                    Ventana Anticipada (7 días) y Avance Automático al
--                    Completar Doble Firma en OT.
-- Idempotente: puede ejecutarse múltiples veces de forma segura.
-- ============================================================================

USE [MacsaCMMS];
GO

SET NOCOUNT ON;
GO

PRINT N'>> [1/4] Creando tabla dbo.OrdenTrabajoActividadPreventiva (si no existe)...';

IF OBJECT_ID(N'dbo.OrdenTrabajoActividadPreventiva', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.OrdenTrabajoActividadPreventiva (
        OrdenTrabajoId        NVARCHAR(20) NOT NULL,
        ActividadId           BIGINT       NOT NULL,
        PlanId                NVARCHAR(20) NOT NULL,
        FechaProgramadaCiclo  DATETIME2(3) NULL,
        Completada            BIT          NOT NULL CONSTRAINT DF_OTAP_Completada DEFAULT (0),
        CreadoEn              DATETIME2(3) NOT NULL CONSTRAINT DF_OTAP_CreadoEn DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_OrdenTrabajoActividadPreventiva PRIMARY KEY (OrdenTrabajoId, ActividadId),
        CONSTRAINT FK_OTAP_OT   FOREIGN KEY (OrdenTrabajoId) REFERENCES dbo.OrdenTrabajo(OrdenTrabajoId) ON DELETE CASCADE,
        CONSTRAINT FK_OTAP_Act  FOREIGN KEY (ActividadId)    REFERENCES dbo.PlanPreventivoActividad(ActividadId) ON DELETE CASCADE,
        CONSTRAINT FK_OTAP_Plan FOREIGN KEY (PlanId)         REFERENCES dbo.PlanPreventivo(PlanId)
    );

    CREATE NONCLUSTERED INDEX IX_OTAP_ActividadId ON dbo.OrdenTrabajoActividadPreventiva(ActividadId);
    CREATE NONCLUSTERED INDEX IX_OTAP_PlanId ON dbo.OrdenTrabajoActividadPreventiva(PlanId);
    PRINT N'  [OK] Tabla dbo.OrdenTrabajoActividadPreventiva creada.';
END
ELSE
BEGIN
    PRINT N'  [OK] Tabla dbo.OrdenTrabajoActividadPreventiva ya existe.';
END;
GO

PRINT N'>> [2/4] Creando función auxiliar dbo.fnCalcularSiguienteFechaPreventiva...';
GO

CREATE OR ALTER FUNCTION dbo.fnCalcularSiguienteFechaPreventiva (
    @FechaBase   DATETIME2(3),
    @Intervalo   INT,
    @Unidad      NVARCHAR(20),
    @Frecuencia  NVARCHAR(20),
    @FechaCorte  DATE
)
RETURNS DATETIME2(3)
AS
BEGIN
    DECLARE @Int INT = CASE WHEN ISNULL(@Intervalo, 0) > 0 THEN @Intervalo ELSE 1 END;
    DECLARE @Uni NVARCHAR(20) = LOWER(LTRIM(RTRIM(ISNULL(@Unidad, N''))));
    DECLARE @Freq NVARCHAR(20) = LOWER(LTRIM(RTRIM(ISNULL(@Frecuencia, N''))));

    -- Fallback a Frecuencia si UnidadFrecuencia viene vacía
    IF @Uni = N''
    BEGIN
        IF @Freq IN (N'daily', N'diaria') BEGIN SET @Uni = N'dias'; SET @Int = 1; END
        ELSE IF @Freq IN (N'weekly', N'semanal') BEGIN SET @Uni = N'semanas'; SET @Int = 1; END
        ELSE IF @Freq IN (N'biweekly', N'quincenal') BEGIN SET @Uni = N'dias'; SET @Int = 15; END
        ELSE IF @Freq IN (N'bimonthly', N'bimestral') BEGIN SET @Uni = N'meses'; SET @Int = 2; END
        ELSE IF @Freq IN (N'quarterly', N'trimestral') BEGIN SET @Uni = N'meses'; SET @Int = 3; END
        ELSE IF @Freq IN (N'semiannual', N'semestral') BEGIN SET @Uni = N'meses'; SET @Int = 6; END
        ELSE IF @Freq IN (N'annual', N'anual') BEGIN SET @Uni = N'anios'; SET @Int = 1; END
        ELSE IF @Freq IN (N'biannual', N'bianual') BEGIN SET @Uni = N'anios'; SET @Int = 2; END
        ELSE BEGIN SET @Uni = N'meses'; SET @Int = 1; END;
    END;

    DECLARE @Next DATETIME2(3) = @FechaBase;
    DECLARE @Guard INT = 0;

    -- Avanza manteniendo el calendario original del plan hasta quedar posterior a la fecha de corte
    WHILE @Guard < 200 AND (@Next = @FechaBase OR CAST(@Next AS DATE) <= @FechaCorte)
    BEGIN
        SET @Next = CASE
            WHEN @Uni IN (N'dia', N'dias', N'días', N'day', N'days')       THEN DATEADD(DAY, @Int, @Next)
            WHEN @Uni IN (N'semana', N'semanas', N'week', N'weeks')        THEN DATEADD(WEEK, @Int, @Next)
            WHEN @Uni IN (N'anio', N'anios', N'año', N'años', N'anos', N'year', N'years') THEN DATEADD(YEAR, @Int, @Next)
            ELSE DATEADD(MONTH, @Int, @Next)
        END;
        SET @Guard += 1;
    END;

    RETURN @Next;
END;
GO

PRINT N'>> [3/4] Actualizando dbo.uspGenerarOrdenTrabajoPreventivaMes...';
GO

CREATE OR ALTER PROCEDURE dbo.uspGenerarOrdenTrabajoPreventivaMes
    @PlanId             NVARCHAR(20),
    @Anio               INT,
    @Mes                INT,
    @CreadoPorUsuarioId INT = NULL,
    @CreadoPorNombre    NVARCHAR(100) = N'',
    @NuevaOrdenId       NVARCHAR(20) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @CodigoPadre NVARCHAR(60), @NombrePadre NVARCHAR(200), @AreaId NVARCHAR(15), @NombreArea NVARCHAR(200),
                @PlanDesc NVARCHAR(MAX), @PlanStatus NVARCHAR(15), @PlanProxima DATETIME2(3);

        SELECT @CodigoPadre = CodigoActivo,
               @NombrePadre = NombreActivo,
               @AreaId      = AreaId,
               @NombreArea  = NombreArea,
               @PlanDesc    = Descripcion,
               @PlanStatus  = Estado,
               @PlanProxima = ProximaFecha
          FROM dbo.PlanPreventivo WITH (UPDLOCK, HOLDLOCK)
         WHERE PlanId = @PlanId;

        IF @CodigoPadre IS NULL
            RAISERROR(N'El plan preventivo no existe.', 16, 1);

        IF @PlanStatus <> 'active'
            RAISERROR(N'El plan preventivo no está activo.', 16, 1);

        DECLARE @Hoy DATE = CAST(SYSUTCDATETIME() AS DATE);
        DECLARE @LimiteAnticipado DATE = DATEADD(DAY, 7, @Hoy);
        DECLARE @TieneActividades BIT = 0;

        IF EXISTS (SELECT 1 FROM dbo.PlanPreventivoActividad WHERE PlanId = @PlanId AND Estado = 'active')
            SET @TieneActividades = 1;

        DECLARE @ActividadesElegibles TABLE (
            ActividadId           BIGINT PRIMARY KEY,
            CodigoHijo            NVARCHAR(60),
            NombreHijo            NVARCHAR(200),
            Tarea                 NVARCHAR(300),
            Horas                 DECIMAL(5,2),
            FechaProgramadaCiclo  DATETIME2(3)
        );

        IF @TieneActividades = 1
        BEGIN
            -- Solo actividades vencidas, de hoy o dentro de los próximos 7 días (o del mes elegido si ya está en ventana),
            -- y que NO tengan ya una OT abierta en curso.
            INSERT INTO @ActividadesElegibles (ActividadId, CodigoHijo, NombreHijo, Tarea, Horas, FechaProgramadaCiclo)
            SELECT act.ActividadId,
                   act.CodigoActivoHijo,
                   act.NombreActivoHijo,
                   act.DescripcionActividad,
                   act.HorasEstimadas,
                   act.ProximaFecha
              FROM dbo.PlanPreventivoActividad act WITH (UPDLOCK, HOLDLOCK)
             WHERE act.PlanId = @PlanId
               AND act.Estado = 'active'
               AND (
                   CAST(act.ProximaFecha AS DATE) <= @LimiteAnticipado
                   OR (YEAR(act.ProximaFecha) = @Anio AND MONTH(act.ProximaFecha) = @Mes AND CAST(act.ProximaFecha AS DATE) <= @LimiteAnticipado)
               )
               AND NOT EXISTS (
                   SELECT 1
                     FROM dbo.OrdenTrabajoActividadPreventiva otap
                     JOIN dbo.OrdenTrabajo ot ON ot.OrdenTrabajoId = otap.OrdenTrabajoId
                    WHERE otap.ActividadId = act.ActividadId
                      AND ot.Estado IN ('pending', 'inProgress', 'in_progress', 'paused', 'reviewPending', 'rescheduled')
               );

            IF NOT EXISTS (SELECT 1 FROM @ActividadesElegibles)
            BEGIN
                IF EXISTS (
                    SELECT 1
                      FROM dbo.OrdenTrabajoActividadPreventiva otap
                      JOIN dbo.OrdenTrabajo ot ON ot.OrdenTrabajoId = otap.OrdenTrabajoId
                     WHERE otap.PlanId = @PlanId
                       AND ot.Estado IN ('pending', 'inProgress', 'in_progress', 'paused', 'reviewPending', 'rescheduled')
                )
                    RAISERROR(N'Las actividades próximas o vencidas de este plan ya cuentan con una orden de trabajo abierta en curso.', 16, 1);
                ELSE
                    RAISERROR(N'Aún no hay actividades dentro de la ventana de 7 días previos o vencidas para generar orden de trabajo.', 16, 1);
            END;
        END
        ELSE
        BEGIN
            -- Plan general (sin actividades hijas): máximo 1 OT abierta a la vez para este plan
            DECLARE @OTExistente NVARCHAR(20);
            SELECT TOP 1 @OTExistente = OrdenTrabajoId
              FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
             WHERE PlanPreventivoId = @PlanId
               AND Estado IN ('pending', 'inProgress', 'in_progress', 'paused', 'reviewPending', 'rescheduled');

            IF @OTExistente IS NOT NULL
            BEGIN
                DECLARE @MsgDup NVARCHAR(250) = CONCAT(N'Este plan preventivo general ya tiene una orden de trabajo abierta (', @OTExistente, N'). Debe completarse o cancelarse antes de generar otra.');
                RAISERROR(@MsgDup, 16, 1);
            END;

            IF CAST(@PlanProxima AS DATE) > @LimiteAnticipado
                RAISERROR(N'Solo se puede generar la OT preventiva cuando falten 7 días o menos para su fecha programada.', 16, 1);
        END;

        DECLARE @cnt TABLE (v INT NOT NULL);
        UPDATE dbo.Contador WITH (UPDLOCK, HOLDLOCK)
           SET SiguienteNumero += 1
         OUTPUT inserted.SiguienteNumero INTO @cnt(v)
          WHERE Nombre = 'work_orders';

        DECLARE @seq INT; SELECT @seq = v FROM @cnt;
        SET @NuevaOrdenId = CONCAT('OT-', YEAR(SYSUTCDATETIME()), '-', FORMAT(@seq, '0000'));

        DECLARE @DescripcionOT NVARCHAR(MAX) =
            CONCAT(N'Mantenimiento preventivo según plan ', @PlanId, N' (', @Mes, N'/', @Anio, N') - ', @NombrePadre, N'.',
                   CASE WHEN NULLIF(LTRIM(RTRIM(COALESCE(@PlanDesc, N''))), N'') IS NOT NULL
                        THEN CONCAT(CHAR(13), CHAR(10), @PlanDesc)
                        ELSE N'' END);

        IF EXISTS (SELECT 1 FROM @ActividadesElegibles)
        BEGIN
            SET @DescripcionOT += CONCAT(CHAR(13), CHAR(10), N'Actividades en Componentes:');
            SELECT @DescripcionOT += CONCAT(CHAR(13), CHAR(10), N' • [', CodigoHijo, N' - ', NombreHijo, N']: ', Tarea)
              FROM @ActividadesElegibles;
        END;

        INSERT INTO dbo.OrdenTrabajo (
            OrdenTrabajoId, CodigoActivo, NombreActivo, AreaId, NombreArea,
            Descripcion, Estado, Prioridad, PlanPreventivoId, FechaProgramada,
            CreadoPorUsuarioId, CreadoPorNombreUsuario, CreadoEn
        )
        VALUES (
            @NuevaOrdenId, @CodigoPadre, @NombrePadre, @AreaId, @NombreArea,
            @DescripcionOT,
            'pending', 'medium', @PlanId, @PlanProxima,
            @CreadoPorUsuarioId, @CreadoPorNombre, SYSUTCDATETIME()
        );

        INSERT INTO dbo.TipoTrabajoOrdenTrabajo (OrdenTrabajoId, TipoTrabajo)
        VALUES (@NuevaOrdenId, 'preventive');

        IF EXISTS (SELECT 1 FROM @ActividadesElegibles)
        BEGIN
            INSERT INTO dbo.OrdenTrabajoActividadPreventiva (OrdenTrabajoId, ActividadId, PlanId, FechaProgramadaCiclo)
            SELECT @NuevaOrdenId, ActividadId, @PlanId, FechaProgramadaCiclo
              FROM @ActividadesElegibles;
        END;

        ;WITH TodosMateriales AS (
            SELECT Nombre AS Descripcion, Cantidad, Unidad
              FROM dbo.MaterialPreventivo
             WHERE PlanId = @PlanId
            UNION ALL
            SELECT CONCAT(m.NombreMaterial, N' (para ', act.NombreHijo, N')') AS Descripcion, m.Cantidad, m.Unidad
              FROM dbo.PlanPreventivoMaterial m
              JOIN @ActividadesElegibles act ON act.ActividadId = m.ActividadId
        )
        INSERT INTO dbo.MaterialOrdenTrabajo (OrdenTrabajoId, NumeroLinea, Descripcion, Cantidad, Unidad)
        SELECT @NuevaOrdenId, ROW_NUMBER() OVER (ORDER BY (SELECT 1)), Descripcion, Cantidad, Unidad
          FROM TodosMateriales;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@CreadoPorUsuarioId, @CreadoPorNombre, 'WORK_ORDER_CREATED', 'WORK_ORDERS', @NuevaOrdenId,
                CONCAT(N'OT preventiva ', @NuevaOrdenId, N' generada desde plan ', @PlanId, N'.'));

        COMMIT TRANSACTION;
        SELECT @NuevaOrdenId AS NewWorkOrderId, @NuevaOrdenId AS NuevaOrdenId, CAST(0 AS BIT) AS YaExistia;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

PRINT N'>> [4/4] Actualizando dbo.uspOrdenTrabajoActualizarEstado (avanzar ciclo preventivo al completar doble firma)...';
GO

-- Leer y actualizar solo el comportamiento al completar OT preventiva:
-- Si la OT tiene PlanPreventivoId, avanza las actividades incluidas (o el plan general) siguiendo el calendario del plan.
CREATE OR ALTER PROCEDURE dbo.uspPlanPreventivoCompletarDesdeOT
    @WorkOrderId NVARCHAR(20),
    @UserId      INT = NULL,
    @UserName    NVARCHAR(100) = N''
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @PlanId NVARCHAR(20);
    SELECT @PlanId = PlanPreventivoId FROM dbo.OrdenTrabajo WHERE OrdenTrabajoId = @WorkOrderId;
    IF @PlanId IS NULL RETURN;

    DECLARE @Ahora DATETIME2(3) = SYSUTCDATETIME();
    DECLARE @Hoy DATE = CAST(@Ahora AS DATE);

    -- 1. Si hay actividades específicas vinculadas a esta OT, avanzar cada una manteniendo su calendario
    IF EXISTS (SELECT 1 FROM dbo.OrdenTrabajoActividadPreventiva WHERE OrdenTrabajoId = @WorkOrderId)
    BEGIN
        UPDATE dbo.OrdenTrabajoActividadPreventiva
           SET Completada = 1
         WHERE OrdenTrabajoId = @WorkOrderId;

        UPDATE act
           SET act.FechaUltimaEjecucion = @Ahora,
               act.ProximaFecha = dbo.fnCalcularSiguienteFechaPreventiva(
                   act.ProximaFecha,
                   act.IntervaloFrecuencia,
                   act.UnidadFrecuencia,
                   NULL,
                   @Hoy
               )
          FROM dbo.PlanPreventivoActividad act
          INNER JOIN dbo.OrdenTrabajoActividadPreventiva otap
             ON otap.ActividadId = act.ActividadId
         WHERE otap.OrdenTrabajoId = @WorkOrderId;

        -- Recalcular ProximaFecha del plan padre como la mínima actividad activa
        DECLARE @MinActDate DATETIME2(3);
        SELECT @MinActDate = MIN(ProximaFecha)
          FROM dbo.PlanPreventivoActividad
         WHERE PlanId = @PlanId AND Estado = 'active';

        UPDATE dbo.PlanPreventivo
           SET UltimaCompletada = @Ahora,
               UltimaOrdenTrabajoId = @WorkOrderId,
               ProximaFecha = COALESCE(@MinActDate, ProximaFecha)
         WHERE PlanId = @PlanId;
    END
    ELSE
    BEGIN
        -- 2. Plan general (o sin actividades registradas en tabla puente): avanzar el plan padre manteniendo su calendario
        UPDATE dbo.PlanPreventivo
           SET UltimaCompletada = @Ahora,
               UltimaOrdenTrabajoId = @WorkOrderId,
               ProximaFecha = dbo.fnCalcularSiguienteFechaPreventiva(
                   ProximaFecha,
                   IntervaloFrecuencia,
                   UnidadFrecuencia,
                   Frecuencia,
                   @Hoy
               )
         WHERE PlanId = @PlanId;
    END;

    INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
    VALUES (@UserId, @UserName, 'PREVENTIVE_PLAN_EXECUTED', 'PREVENTIVE', @PlanId,
            CONCAT(N'Ciclo preventivo actualizado automáticamente al completar OT ', @WorkOrderId, N'.'));
END;
GO

IF DATABASE_PRINCIPAL_ID(N'macsa_app') IS NOT NULL
BEGIN
    GRANT EXECUTE ON dbo.uspGenerarOrdenTrabajoPreventivaMes TO [macsa_app];
    GRANT EXECUTE ON dbo.uspPlanPreventivoCompletarDesdeOT TO [macsa_app];
END;
GO

PRINT N'>> Parte 1 lista. Ahora actualizando uspOrdenTrabajoActualizarEstado...';
GO

CREATE OR ALTER PROCEDURE dbo.uspOrdenTrabajoActualizarEstado
    @WorkOrderId           NVARCHAR(20),
    @NewStatus             NVARCHAR(20),
    @UserId                INT = NULL,
    @UserName              NVARCHAR(100) = N'',
    @MotivoPausa           NVARCHAR(500) = NULL,
    @MotivoReprogramacion  NVARCHAR(500) = NULL,
    @FechaReprogramacion   DATETIME2(3) = NULL,
    @HorasReales           DECIMAL(6,2) = NULL,
    @TrabajoRealizado      NVARCHAR(MAX) = NULL,
    @Observaciones         NVARCHAR(MAX) = NULL,
    @TipoAprobacion        NVARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @EstadoActual NVARCHAR(20);
        DECLARE @FInicio DATETIME2(3);
        DECLARE @FUltimaPausa DATETIME2(3);
        DECLARE @MinPausa INT;
        DECLARE @MantAprobadaEn DATETIME2(3);
        DECLARE @CalidadAprobadaEn DATETIME2(3);
        DECLARE @RepId BIGINT;
        DECLARE @EsExterno BIT;

        SELECT @EstadoActual = Estado,
               @FInicio = FechaInicioReal,
               @FUltimaPausa = FechaUltimaPausa,
               @MinPausa = COALESCE(MinutosPausaAcumulados, 0),
               @MantAprobadaEn = AprobadoEn,
               @CalidadAprobadaEn = AprobadoCalidadEn,
               @RepId = ReporteId,
               @EsExterno = EsPersonalExterno
          FROM dbo.OrdenTrabajo WITH (UPDLOCK, HOLDLOCK)
         WHERE OrdenTrabajoId = @WorkOrderId;

        IF @EstadoActual IS NULL
        BEGIN
            RAISERROR(N'La orden de trabajo no existe.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END;

        -- Si ejecuta personal interno y el usuario está vinculado a un EmpleadoId,
        -- garantizar vínculo normalizado en dbo.OrdenTrabajoPersonal.
        IF @EsExterno = 0 AND @UserId IS NOT NULL AND @NewStatus IN ('inProgress', 'reviewPending')
        BEGIN
            DECLARE @ExecutorEmpId INT = NULL;
            SELECT @ExecutorEmpId = EmpleadoId FROM dbo.Usuario WHERE UsuarioId = @UserId;
            IF @ExecutorEmpId IS NOT NULL
               AND NOT EXISTS (SELECT 1 FROM dbo.OrdenTrabajoPersonal WHERE OrdenTrabajoId = @WorkOrderId AND EmpleadoId = @ExecutorEmpId)
            BEGIN
                INSERT INTO dbo.OrdenTrabajoPersonal (OrdenTrabajoId, EmpleadoId, EsResponsable)
                VALUES (@WorkOrderId, @ExecutorEmpId, 1);
            END;
        END;

        DECLARE @KardexAccion NVARCHAR(40) = 'WORK_ORDER_STATUS_CHANGED';
        DECLARE @KardexDetalle NVARCHAR(500) = CONCAT(N'Estado de OT ', @WorkOrderId, N' cambiado de ', @EstadoActual, N' a ', @NewStatus, N'.');
        DECLARE @EstadoResultante NVARCHAR(20) = @NewStatus;
        DECLARE @DobleAprobacionCompleta BIT = 0;

        IF @NewStatus = 'inProgress' AND @EstadoActual <> 'reviewPending'
        BEGIN
            IF @FInicio IS NULL
            BEGIN
                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       FechaInicioReal = SYSUTCDATETIME(),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
                SET @KardexAccion = 'WORK_ORDER_STARTED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' iniciada por ', CASE WHEN @EsExterno = 1 THEN N'Personal Externo (reg. por ' + @UserName + N')' ELSE N'técnico ' + @UserName END, N'.');
            END
            ELSE IF @EstadoActual = 'paused' AND @FUltimaPausa IS NOT NULL
            BEGIN
                DECLARE @MinPausaTranscurridos INT = DATEDIFF(MINUTE, @FUltimaPausa, SYSUTCDATETIME());
                IF @MinPausaTranscurridos < 0 SET @MinPausaTranscurridos = 0;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       MinutosPausaAcumulados = @MinPausa + @MinPausaTranscurridos,
                       FechaUltimaPausa = NULL,
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
                SET @KardexAccion = 'WORK_ORDER_RESUMED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' reanudada por ', @UserName, N'.');
            END
            ELSE
            BEGIN
                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'inProgress',
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
            END;
        END
        ELSE IF @EstadoActual = 'reviewPending' AND @NewStatus = 'inProgress'
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = 'inProgress',
                   AprobadoPorUsuarioId = NULL,
                   AprobadoPorNombreUsuario = NULL,
                   AprobadoEn = NULL,
                   AprobadoCalidadPorUsuarioId = NULL,
                   AprobadoCalidadPorNombreUsuario = NULL,
                   AprobadoCalidadEn = NULL,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_REOPENED';
            SET @KardexDetalle = CONCAT(
                N'OT ', @WorkOrderId, N' reabierta y devuelta a ejecución por ', @UserName,
                CASE WHEN NULLIF(LTRIM(RTRIM(COALESCE(@Observaciones, N''))), N'') IS NOT NULL
                     THEN CONCAT(N'. Observaciones: ', LTRIM(RTRIM(@Observaciones)))
                     ELSE N'.' END
            );
        END
        ELSE IF @NewStatus = 'paused'
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = 'paused',
                   FechaUltimaPausa = SYSUTCDATETIME(),
                   MotivoPausa = COALESCE(@MotivoPausa, N'Pausa temporal'),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_PAUSED';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' pausada por ', @UserName, N'. Motivo: ', COALESCE(@MotivoPausa, N'Sin motivo'));
        END
        ELSE IF @NewStatus = 'reviewPending'
        BEGIN
            DECLARE @FInicioCalc DATETIME2(3) = COALESCE(@FInicio, SYSUTCDATETIME());
            DECLARE @MinutosTotales INT = DATEDIFF(MINUTE, @FInicioCalc, SYSUTCDATETIME()) - @MinPausa;
            IF @MinutosTotales < 1 SET @MinutosTotales = 1;

            DECLARE @HorasCalculadas DECIMAL(6,2) = CAST(ROUND(CAST(@MinutosTotales AS DECIMAL(10,2)) / 60.0, 2) AS DECIMAL(6,2));
            DECLARE @HorasFinales DECIMAL(6,2) = COALESCE(@HorasReales, @HorasCalculadas);

            UPDATE dbo.OrdenTrabajo
               SET Estado = 'reviewPending',
                   FechaFinReal = SYSUTCDATETIME(),
                   HorasReales = @HorasFinales,
                   DescripcionTrabajoRealizado = COALESCE(@TrabajoRealizado, @Observaciones, DescripcionTrabajoRealizado),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_SUBMITTED_FOR_REVIEW';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' finalizada ', CASE WHEN @EsExterno = 1 THEN N'(Personal Externo) ' ELSE N'por ' + @UserName + N' ' END, N'y enviada a doble validación (Horas reales: ', CAST(@HorasFinales AS VARCHAR(10)), N'h).');
        END
        ELSE IF @NewStatus = 'completed'
        BEGIN
            IF @EstadoActual = 'completed'
            BEGIN
                RAISERROR(N'La orden de trabajo ya está aprobada y cerrada.', 16, 1);
                ROLLBACK TRANSACTION;
                RETURN;
            END;

            DECLARE @TipoAprob NVARCHAR(20) = LOWER(LTRIM(RTRIM(COALESCE(@TipoAprobacion, N'maintenance'))));
            IF @TipoAprob NOT IN ('maintenance', 'quality')
            BEGIN
                RAISERROR(N'Tipo de aprobación inválido. Debe ser maintenance o quality.', 16, 1);
                ROLLBACK TRANSACTION;
                RETURN;
            END;

            IF @TipoAprob = 'quality'
            BEGIN
                IF @CalidadAprobadaEn IS NOT NULL
                BEGIN
                    RAISERROR(N'Esta orden de trabajo ya cuenta con la aprobación de Calidad.', 16, 1);
                    ROLLBACK TRANSACTION;
                    RETURN;
                END;

                SET @CalidadAprobadaEn = SYSUTCDATETIME();
                UPDATE dbo.OrdenTrabajo
                   SET AprobadoCalidadPorUsuarioId = @UserId,
                       AprobadoCalidadPorNombreUsuario = @UserName,
                       AprobadoCalidadEn = @CalidadAprobadaEn,
                       ResponsableAccHaccp = COALESCE(NULLIF(LTRIM(RTRIM(ResponsableAccHaccp)), N''), @UserName),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                SET @KardexAccion = 'WORK_ORDER_QUALITY_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' aprobada por Calidad (', @UserName, N').');
            END
            ELSE
            BEGIN
                IF @MantAprobadaEn IS NOT NULL
                BEGIN
                    RAISERROR(N'Esta orden de trabajo ya cuenta con la aprobación de Mantenimiento.', 16, 1);
                    ROLLBACK TRANSACTION;
                    RETURN;
                END;

                SET @MantAprobadaEn = SYSUTCDATETIME();
                UPDATE dbo.OrdenTrabajo
                   SET AprobadoPorUsuarioId = @UserId,
                       AprobadoPorNombreUsuario = @UserName,
                       AprobadoEn = @MantAprobadaEn,
                       ResponsableJefeMantenimiento = COALESCE(NULLIF(LTRIM(RTRIM(ResponsableJefeMantenimiento)), N''), @UserName),
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                SET @KardexAccion = 'WORK_ORDER_MAINTENANCE_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' aprobada por Jefatura de Mantenimiento (', @UserName, N').');
            END;

            IF @MantAprobadaEn IS NOT NULL AND @CalidadAprobadaEn IS NOT NULL
            BEGIN
                SET @EstadoResultante = 'completed';
                SET @DobleAprobacionCompleta = 1;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'completed',
                       EstaCompletada = 1,
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;

                EXEC dbo.uspPlanPreventivoCompletarDesdeOT @WorkOrderId = @WorkOrderId, @UserId = @UserId, @UserName = @UserName;

                IF @RepId IS NOT NULL
                BEGIN
                    UPDATE dbo.ReporteAveria
                       SET Estado = 'resolved',
                           ResueltoPorUsuarioId = @UserId,
                           ResueltoPorNombreUsuario = @UserName,
                           ResueltoEn = SYSUTCDATETIME()
                     WHERE ReporteId = @RepId;
                END;

                INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
                VALUES (@UserId, @UserName, @KardexAccion, 'WORK_ORDERS', @WorkOrderId, @KardexDetalle);

                SET @KardexAccion = 'WORK_ORDER_APPROVED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' cerrada definitivamente al completar doble aprobación (Mantenimiento + Calidad). Última firma: ', @UserName, N'.');
            END
            ELSE
            BEGIN
                SET @EstadoResultante = 'reviewPending';
                SET @DobleAprobacionCompleta = 0;

                UPDATE dbo.OrdenTrabajo
                   SET Estado = 'reviewPending',
                       ActualizadoEn = SYSUTCDATETIME()
                 WHERE OrdenTrabajoId = @WorkOrderId;
            END;
        END
        ELSE IF @NewStatus IN ('rescheduled', 'unfulfilled') OR @FechaReprogramacion IS NOT NULL
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = @NewStatus,
                   FechaReprogramacion = COALESCE(@FechaReprogramacion, FechaReprogramacion),
                   MotivoIncumplimiento = COALESCE(@MotivoReprogramacion, @Observaciones, MotivoIncumplimiento),
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            SET @KardexAccion = 'WORK_ORDER_RESCHEDULED';
            SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' reprogramada por ', @UserName, N'. Motivo: ', COALESCE(@MotivoReprogramacion, N'Sin motivo'));
        END
        ELSE
        BEGIN
            UPDATE dbo.OrdenTrabajo
               SET Estado = @NewStatus,
                   ActualizadoEn = SYSUTCDATETIME()
             WHERE OrdenTrabajoId = @WorkOrderId;

            IF @NewStatus = 'cancelled'
            BEGIN
                SET @KardexAccion = 'WORK_ORDER_CANCELLED';
                SET @KardexDetalle = CONCAT(N'OT ', @WorkOrderId, N' cancelada por ', @UserName, N'.');
            END;
        END;

        INSERT INTO dbo.BitacoraKardex (UsuarioId, NombreUsuario, Accion, Modulo, EntidadId, Detalles)
        VALUES (@UserId, @UserName, @KardexAccion, 'WORK_ORDERS', @WorkOrderId, @KardexDetalle);

        COMMIT TRANSACTION;

        SELECT OrdenTrabajoId AS WorkOrderId,
               Estado AS Status,
               AprobadoPorUsuarioId,
               AprobadoPorNombreUsuario,
               AprobadoEn,
               AprobadoCalidadPorUsuarioId,
               AprobadoCalidadPorNombreUsuario,
               AprobadoCalidadEn,
               EsPersonalExterno,
               @DobleAprobacionCompleta AS DoubleApprovalComplete
          FROM dbo.OrdenTrabajo
         WHERE OrdenTrabajoId = @WorkOrderId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
IF DATABASE_PRINCIPAL_ID(N'macsa_app') IS NOT NULL GRANT EXECUTE ON dbo.uspOrdenTrabajoActualizarEstado TO [macsa_app];
GO
PRINT N'>> PARCHE 2026-12-22 APLICADO CON ÉXITO.';
GO
