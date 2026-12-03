/* ==========================================================================
   PATCH 2026-12-01: Métricas ejecutivas del Dashboard
   - Activos contados exclusivamente a nivel Padre (Nivel = 'equipment')
   - Diferenciación entre equipos de proceso (afectan producción) y generales
   - Conteo exacto de averías abiertas (con o sin OT) y por impacto a proceso
   - Conteo completo de OTs abiertas en sus 5 estados activos:
     pending, inProgress, paused, reviewPending, rescheduled
   - Cálculo real de cumplimiento PM y preventivos vencidos/próximos
   ========================================================================== */

USE MacsaCMMS;
GO

CREATE OR ALTER PROCEDURE dbo.uspDashboardObtenerEstadisticas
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
         WHERE Estado = 'active' AND ProximaFecha < @Ahora
    );

    SELECT
        -- Activos a nivel Padre (Nivel = 'equipment')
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

        -- Diferenciación de equipos de proceso (producción) vs generales a nivel Padre
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 1)
            AS ProcessParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 1)
            AS ProcessParentTotalAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado = 'active' AND EsEquipoProceso = 0)
            AS GeneralParentActiveAssets,
        (SELECT COUNT(*) FROM dbo.Activo WHERE Nivel = 'equipment' AND Estado IN ('active', 'inactive') AND EsEquipoProceso = 0)
            AS GeneralParentTotalAssets,

        -- Averías abiertas (reportadas o en OT) e impacto en producción
        (SELECT COUNT(*) FROM dbo.ReporteAveria WHERE Estado IN ('reported', 'inWorkOrder'))
            AS PendingBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria WHERE Estado IN ('reported', 'inWorkOrder'))
            AS OpenBreakdowns,
        (SELECT COUNT(*) FROM dbo.ReporteAveria WHERE Estado = 'reported')
            AS UnassignedBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND (ISNULL(a.EsEquipoProceso, 0) = 1 OR ISNULL(p.EsEquipoProceso, 0) = 1))
            AS OpenProcessBreakdowns,
        (SELECT COUNT(*)
           FROM dbo.ReporteAveria r
           LEFT JOIN dbo.Activo a ON a.CodigoActivo = r.CodigoActivo
           LEFT JOIN dbo.Activo p ON p.CodigoActivo = a.CodigoActivoPadre
          WHERE r.Estado IN ('reported', 'inWorkOrder')
            AND ISNULL(a.EsEquipoProceso, 0) = 0
            AND ISNULL(p.EsEquipoProceso, 0) = 0)
            AS OpenGeneralBreakdowns,

        -- Órdenes de Trabajo (todos los estados activos incluidos)
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled'))
            AS PendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado IN ('pending', 'inProgress', 'paused', 'reviewPending', 'rescheduled'))
            AS OpenWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'pending')
            AS WaitingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'inProgress')
            AS InProgressWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'paused')
            AS PausedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'reviewPending')
            AS ReviewPendingWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'rescheduled')
            AS RescheduledWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'completed')
            AS CompletedWorkOrders,
        (SELECT COUNT(*) FROM dbo.OrdenTrabajo WHERE Estado = 'cancelled')
            AS CancelledWorkOrders,

        -- Preventivos
        @ActivePm AS ActivePreventiveSchedules,
        @OverduePm AS OverduePreventiveSchedules,
        (SELECT COUNT(*) FROM dbo.PlanPreventivo
          WHERE Estado = 'active' AND ProximaFecha BETWEEN @Ahora AND @En7Dias)
            AS UrgentPreventiveSchedules,
        CASE
            WHEN @ActivePm = 0 THEN CAST(100.0 AS DECIMAL(5,1))
            ELSE CAST(((@ActivePm - @OverduePm) * 100.0) / @ActivePm AS DECIMAL(5,1))
        END AS PmComplianceRate,

        -- Kardex
        (SELECT COUNT(*) FROM dbo.BitacoraKardex) AS TotalKardexLogs;
END;
GO
