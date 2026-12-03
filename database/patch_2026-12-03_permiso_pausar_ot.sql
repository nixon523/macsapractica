-- ============================================================================
-- PARCHE RBAC: SEPARAR work_order.pause Y work_order.reschedule (2026-12-03)
-- 1) Registra work_order.pause y work_order.reschedule en dbo.Permiso
-- 2) Otorga ambos por defecto solo a admin y jefe en dbo.RolPermiso
--    (NO a tecnico, evitando que personal de mantenimiento pause o reprograme
--     órdenes de trabajo sin permiso explícito)
-- 3) Backfill idempotente en dbo.UsuarioPermiso para admin/jefe con
--    PermisosPersonalizados = 0 y limpieza en usuarios estándar de otros roles
-- ============================================================================
USE [MacsaCMMS];
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1. Registrar nuevos permisos granulares
INSERT INTO dbo.Permiso (CodigoPermiso)
SELECT p.CodigoPermiso
  FROM (VALUES (N'work_order.pause'), (N'work_order.reschedule')) AS p(CodigoPermiso)
 WHERE NOT EXISTS (
     SELECT 1 FROM dbo.Permiso ex WHERE ex.CodigoPermiso = p.CodigoPermiso
 );
GO

-- 2. Sincronizar dbo.RolPermiso (solo admin y jefe por defecto)
DELETE FROM dbo.RolPermiso
 WHERE CodigoPermiso IN (N'work_order.pause', N'work_order.reschedule')
   AND CodigoRol NOT IN (N'admin', N'jefe');

INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso)
SELECT r.CodigoRol, p.CodigoPermiso
  FROM dbo.Rol r
 CROSS JOIN (VALUES (N'work_order.pause'), (N'work_order.reschedule')) AS p(CodigoPermiso)
 WHERE r.CodigoRol IN (N'admin', N'jefe')
   AND NOT EXISTS (
       SELECT 1 FROM dbo.RolPermiso rp
        WHERE rp.CodigoRol = r.CodigoRol AND rp.CodigoPermiso = p.CodigoPermiso
   );
GO

-- 3. Backfill idempotente para admin/jefe no personalizados y limpieza para roles estándar sin este permiso
INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
SELECT u.UsuarioId, rp.CodigoPermiso
  FROM dbo.Usuario u
  JOIN dbo.RolPermiso rp ON rp.CodigoRol = u.CodigoRol
 WHERE u.PermisosPersonalizados = 0
   AND u.CodigoRol IN (N'admin', N'jefe')
   AND rp.CodigoPermiso IN (N'work_order.pause', N'work_order.reschedule')
   AND NOT EXISTS (
       SELECT 1 FROM dbo.UsuarioPermiso up
        WHERE up.UsuarioId = u.UsuarioId AND up.CodigoPermiso = rp.CodigoPermiso
   );

DELETE up
  FROM dbo.UsuarioPermiso up
  JOIN dbo.Usuario u ON u.UsuarioId = up.UsuarioId
 WHERE u.PermisosPersonalizados = 0
   AND u.CodigoRol NOT IN (N'admin', N'jefe')
   AND up.CodigoPermiso IN (N'work_order.pause', N'work_order.reschedule');
GO
