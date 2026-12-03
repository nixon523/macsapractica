/* ==========================================================================
   PATCH 2026-12-02: Soporte de filtro de fechas en uspDashboardObtenerEstadisticas
   - Parámetros opcionales @FechaInicio y @FechaFin (NULL = Histórico completo)
   - Activos Padre y Proceso/Generales mantienen fotografía vigente de planta
   - Averías abiertas/resueltas, OTs abiertas (5 estados), OTs completadas (por fecha
     de cierre/doble aprobación), OTs canceladas y cumplimiento PM filtradas al rango
   - Retorna también GlobalOpenWorkOrders y GlobalOpenBreakdowns para visibilidad
     de backlog acumulado cuando el usuario filtra un mes/semana específica
   ========================================================================== */

USE MacsaCMMS;
GO

CREATE OR ALTER PROCEDURE dbo.uspDashboardObtenerEstadisticas
    @FechaInicio DATETIME2(3) = NULL,
    @FechaFin    DATETIME2(3) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Ahora DATETIME2(3) = SYSUTCDATETIME();
    DECLARE @En7Dias DATETIME2(3) = DATEADD(DAY, 7, @Ahora);

    DECLARE @ActivePm INT = (
        SELECT COUNT(*) FROM dbo.PlanPreventivo WHERE Estado = 'active'
    );
    DECLARE @OverduePm INT = (
        SELECT COUNT(*) FROM dbo.PlanPreventivo
         WHERE Estado = 'active'
           AND ProximaFecha < @Ahora
           AND (@FechaFin IS NULL OR ProximaFecha <= @FechaFin)
    );

    -- Órdenes Preventivas dentro del rango solicitado (si existen)
    DECLARE @PeriodPmCompleted INT = (
        SELECT COUNT(*)
          FROM dbo.OrdenTrabajo ot
         WHERE ot.Estado = 'completed'
           AND (ot.PlanPreventivoId IS NOT NULL
                OR EXISTS (SELECT 1 FROM dbo.TipoTrabajoOrdenTrabajo ott WHERE ott.OrdenTrabajoId = ot.OrdenTrabajoId AND ott.TipoTrabajo = 'preventive'))
           AND (@FechaInicio IS NULL OR COALESCE(
                    CASE
                        WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                        ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                    END,
                    ot.FechaFinReal,
                    ot.CreadoEn,
                    ot.FechaProgramada
                ) >= @FechaInicio)
           AND (@FechaFin IS NULL OR COALESCE(
                    CASE
                        WHEN ot.AprobadoEn IS NOT NULL AND ot.AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN ot.AprobadoEn > ot.AprobadoCalidadEn THEN ot.AprobadoEn ELSE ot.AprobadoCalidadEn END
                        ELSE COALESCE(ot.AprobadoCalidadEn, ot.AprobadoEn)
                    END,
                    ot.FechaFinReal,
                    ot.CreadoEn,
                    ot.FechaProgramada
                ) <= @FechaFin)
    );

    DECLARE @PeriodPmOpen INT = (
        SELECT COUNT(*)
          FROM dbo.OrdenTrabajo ot
         WHERE ot.Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
           AND (ot.PlanPreventivoId IS NOT NULL
                OR EXISTS (SELECT 1 FROM dbo.TipoTrabajoOrdenTrabajo ott WHERE ott.OrdenTrabajoId = ot.OrdenTrabajoId AND ott.TipoTrabajo = 'preventive'))
           AND (@FechaInicio IS NULL OR COALESCE(ot.FechaProgramada, ot.CreadoEn) >= @FechaInicio)
           AND (@FechaFin IS NULL OR COALESCE(ot.FechaProgramada, ot.CreadoEn) <= @FechaFin)
    );

    DECLARE @PeriodPmTotal INT = @PeriodPmCompleted + @PeriodPmOpen;

    SELECT
        -- 1. Fotografía de Activos a nivel Padre (Nivel = 'equipment')
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active')
            AS ActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive'))
            AS TotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active')
            AS ParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive'))
            AS ParentTotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'inactive')
            AS ParentInactiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'transferredDeactivated')
            AS ParentTransferredAssets,

        -- Equipos de proceso (producción) vs generales a nivel Padre
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 1)
            AS ProcessParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 1)
            AS ProcessParentTotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 0)
            AS GeneralParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 0)
            AS GeneralParentTotalAssets,

        -- 2. Averías filtradas al rango (@FechaInicio..@FechaFin) + Backlog global vigente
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS PendingBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS OpenBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado <> 'rejected'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS TotalBreakdownsInPeriod,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado = 'resolved'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS ResolvedBreakdownsInPeriod,
        (SELECT COUNT(*) FROM dbo.ReporteAveria
          WHERE Estado = 'reported'
            AND (@FechaInicio IS NULL OR ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR ReportadoEn <= @FechaFin))
            AS UnassignedBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR r.ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR r.ReportadoEn <= @FechaFin)
            AND (ISNULL(a.EsEquipoProceso, 0) = 1 OR ISNULL(p.EsEquipoProceso, 0) = 1))
            AS OpenProcessBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND (@FechaInicio IS NULL OR r.ReportadoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR r.ReportadoEn <= @FechaFin)
            AND ISNULL(a.EsEquipoProceso, 0) = 0
            AND ISNULL(p.EsEquipoProceso, 0) = 0)
            AS OpenGeneralBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria WHERE Estado IN ('reported', 'inWorkOrder'))
            AS GlobalOpenBreakdowns,

        -- 3. Órdenes de Trabajo filtradas al rango
        -- Abiertas: fecha programada o creación en rango
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS PendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled')
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS OpenWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'pending'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS WaitingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'inProgress'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS InProgressWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'paused'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS PausedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'reviewPending'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS ReviewPendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'rescheduled'
            AND (@FechaInicio IS NULL OR COALESCE(FechaProgramada, CreadoEn) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaProgramada, CreadoEn) <= @FechaFin))
            AS RescheduledWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled'))
            AS GlobalOpenWorkOrders,

        -- Completadas: fecha real de cierre / última aprobación dentro del rango
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'completed'
            AND (@FechaInicio IS NULL OR COALESCE(
                    CASE
                        WHEN AprobadoEn IS NOT NULL AND AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN AprobadoEn > AprobadoCalidadEn THEN AprobadoEn ELSE AprobadoCalidadEn END
                        ELSE COALESCE(AprobadoCalidadEn, AprobadoEn)
                    END,
                    FechaFinReal,
                    CreadoEn,
                    FechaProgramada
                ) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(
                    CASE
                        WHEN AprobadoEn IS NOT NULL AND AprobadoCalidadEn IS NOT NULL
                            THEN CASE WHEN AprobadoEn > AprobadoCalidadEn THEN AprobadoEn ELSE AprobadoCalidadEn END
                        ELSE COALESCE(AprobadoCalidadEn, AprobadoEn)
                    END,
                    FechaFinReal,
                    CreadoEn,
                    FechaProgramada
                ) <= @FechaFin))
            AS CompletedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'completed')
            AS GlobalCompletedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo
          WHERE Estado = 'cancelled'
            AND (@FechaInicio IS NULL OR COALESCE(FechaFinReal, CreadoEn, FechaProgramada) >= @FechaInicio)
            AND (@FechaFin IS NULL OR COALESCE(FechaFinReal, CreadoEn, FechaProgramada) <= @FechaFin))
            AS CancelledWorkOrders,

        -- 4. Preventivos
        @ActivePm AS ActivePreventiveSchedules,
        @OverduePm AS OverduePreventiveSchedules,
        (SELECT COUNT(*) FROM dbo.PlanPreventivo
          WHERE Estado = 'active' AND ProximaFecha BETWEEN @Ahora AND @En7Dias)
            AS UrgentPreventiveSchedules,
        @PeriodPmTotal AS PeriodPmTotal,
        @PeriodPmCompleted AS PeriodPmCompleted,
        CASE
            WHEN @FechaInicio IS NOT NULL AND @PeriodPmTotal > 0
                THEN CAST((@PeriodPmCompleted * 100.0) / @PeriodPmTotal AS DECIMAL(5,1))
            WHEN @ActivePm = 0 THEN CAST(100.0 AS DECIMAL(5,1))
            ELSE CAST(((@ActivePm - @OverduePm) * 100.0) / @ActivePm AS DECIMAL(5,1))
        END AS PmComplianceRate,

        -- 5. Kardex
        (SELECT COUNT(*) FROM dbo.BitacoraKardex
          WHERE (@FechaInicio IS NULL OR RegistradoEn >= @FechaInicio)
            AND (@FechaFin IS NULL OR RegistradoEn <= @FechaFin))
            AS TotalKardexLogs;
END;
GO
