-- ============================================================================
-- PARCHE RBAC GRANULAR Y PERMISOS PERSONALIZADOS POR USUARIO (2026-12-03)
-- 1) Agrega dbo.Usuario.PermisosPersonalizados BIT (permite quitar permisos por defecto del rol)
-- 2) Registra los 34 permisos granulares en dbo.Permiso
-- 3) Sincroniza matriz oficial dbo.RolPermiso (7 roles)
-- 4) Actualiza uspUsuarioObtenerParaLogin, uspUsuarioObtenerTodos, uspUsuarioObtenerPorId,
--    uspUsuarioCrear, uspUsuarioActualizar y uspCatalogosObtener
-- 5) Backfill idempotente de nuevos permisos por defecto para usuarios estándar existentes
-- ============================================================================
USE [MacsaCMMS];
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1. Columna PermisosPersonalizados en dbo.Usuario
IF COL_LENGTH('dbo.Usuario', 'PermisosPersonalizados') IS NULL
BEGIN
    ALTER TABLE dbo.Usuario
        ADD PermisosPersonalizados BIT NOT NULL CONSTRAINT DF_Usuario_PermisosPersonalizados DEFAULT (0);
    PRINT N'  + Columna PermisosPersonalizados agregada a dbo.Usuario.';
END;
GO

-- 2. Catálogo completo de permisos granulares (34 permisos)
DECLARE @Permisos TABLE (CodigoPermiso NVARCHAR(50) NOT NULL PRIMARY KEY);
INSERT INTO @Permisos (CodigoPermiso) VALUES
    (N'dashboard.view'),
    (N'dashboard.export'),
    (N'operation_report.view'),
    (N'operation_report.edit'),
    (N'area.manage'),
    (N'asset.view'),
    (N'asset.create'),
    (N'asset.edit'),
    (N'asset.export'),
    (N'asset.transfer'),
    (N'asset.template_manage'),
    (N'catalog.manage'),
    (N'asset.delete.request'),
    (N'asset.delete.approve'),
    (N'work_order.view'),
    (N'work_order.create'),
    (N'work_order.execute'),
    (N'work_order.approve'),
    (N'work_order.approve_quality'),
    (N'work_order.reopen'),
    (N'work_order.cancel'),
    (N'work_order.print'),
    (N'preventive.view'),
    (N'preventive.manage'),
    (N'preventive.export'),
    (N'kardex.view'),
    (N'breakdown.report'),
    (N'breakdown.view'),
    (N'breakdown.manage'),
    (N'breakdown.export'),
    (N'employee.view'),
    (N'employee.manage'),
    (N'user.manage'),
    (N'app_update.manage');

INSERT INTO dbo.Permiso (CodigoPermiso)
SELECT p.CodigoPermiso
  FROM @Permisos p
 WHERE NOT EXISTS (
     SELECT 1 FROM dbo.Permiso ex WHERE ex.CodigoPermiso = p.CodigoPermiso
 );
GO

-- 3. Matriz oficial dbo.RolPermiso por defecto
DECLARE @Matriz TABLE (CodigoRol NVARCHAR(20) NOT NULL, CodigoPermiso NVARCHAR(50) NOT NULL);

-- admin: todos los permisos
INSERT INTO @Matriz (CodigoRol, CodigoPermiso)
SELECT N'admin', CodigoPermiso FROM dbo.Permiso;

-- jefe (Jefe de Mantenimiento): sin work_order.approve_quality ni user/app_update por defecto; incluye work_order.approve
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'jefe', N'dashboard.view'),
    (N'jefe', N'dashboard.export'),
    (N'jefe', N'operation_report.view'),
    (N'jefe', N'operation_report.edit'),
    (N'jefe', N'area.manage'),
    (N'jefe', N'asset.view'),
    (N'jefe', N'asset.create'),
    (N'jefe', N'asset.edit'),
    (N'jefe', N'asset.export'),
    (N'jefe', N'asset.transfer'),
    (N'jefe', N'asset.template_manage'),
    (N'jefe', N'catalog.manage'),
    (N'jefe', N'asset.delete.request'),
    (N'jefe', N'work_order.view'),
    (N'jefe', N'work_order.create'),
    (N'jefe', N'work_order.execute'),
    (N'jefe', N'work_order.approve'),
    (N'jefe', N'work_order.reopen'),
    (N'jefe', N'work_order.cancel'),
    (N'jefe', N'work_order.print'),
    (N'jefe', N'preventive.view'),
    (N'jefe', N'preventive.manage'),
    (N'jefe', N'preventive.export'),
    (N'jefe', N'kardex.view'),
    (N'jefe', N'breakdown.report'),
    (N'jefe', N'breakdown.view'),
    (N'jefe', N'breakdown.manage'),
    (N'jefe', N'breakdown.export'),
    (N'jefe', N'employee.view'),
    (N'jefe', N'employee.manage');

-- calidad (Calidad / Inocuidad): 2da firma de calidad y devolución a ejecución
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'calidad', N'dashboard.view'),
    (N'calidad', N'operation_report.view'),
    (N'calidad', N'asset.view'),
    (N'calidad', N'work_order.view'),
    (N'calidad', N'work_order.approve_quality'),
    (N'calidad', N'work_order.reopen'),
    (N'calidad', N'work_order.print'),
    (N'calidad', N'preventive.view'),
    (N'calidad', N'kardex.view'),
    (N'calidad', N'breakdown.report'),
    (N'calidad', N'breakdown.view');

-- jefe_area (Jefe de Área / Operaciones)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'jefe_area', N'dashboard.view'),
    (N'jefe_area', N'operation_report.view'),
    (N'jefe_area', N'operation_report.edit'),
    (N'jefe_area', N'asset.view'),
    (N'jefe_area', N'work_order.view'),
    (N'jefe_area', N'work_order.print'),
    (N'jefe_area', N'preventive.view'),
    (N'jefe_area', N'breakdown.report'),
    (N'jefe_area', N'breakdown.view');

-- tecnico (Personal de Mantenimiento)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'tecnico', N'asset.view'),
    (N'tecnico', N'work_order.view'),
    (N'tecnico', N'work_order.execute'),
    (N'tecnico', N'work_order.print'),
    (N'tecnico', N'breakdown.report'),
    (N'tecnico', N'breakdown.view');

-- reportador (Supervisor / Reportador)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'reportador', N'breakdown.report'),
    (N'reportador', N'breakdown.view');

-- lector (Gerente - Solo Lectura / Auditoría; aprobaciones son opcionales por usuario)
INSERT INTO @Matriz (CodigoRol, CodigoPermiso) VALUES
    (N'lector', N'dashboard.view'),
    (N'lector', N'dashboard.export'),
    (N'lector', N'operation_report.view'),
    (N'lector', N'asset.view'),
    (N'lector', N'asset.export'),
    (N'lector', N'work_order.view'),
    (N'lector', N'work_order.print'),
    (N'lector', N'preventive.view'),
    (N'lector', N'preventive.export'),
    (N'lector', N'kardex.view'),
    (N'lector', N'breakdown.view'),
    (N'lector', N'breakdown.export'),
    (N'lector', N'employee.view');

DELETE rp
  FROM dbo.RolPermiso rp
 WHERE NOT EXISTS (
     SELECT 1 FROM @Matriz m
      WHERE m.CodigoRol = rp.CodigoRol AND m.CodigoPermiso = rp.CodigoPermiso
 );

INSERT INTO dbo.RolPermiso (CodigoRol, CodigoPermiso)
SELECT m.CodigoRol, m.CodigoPermiso
  FROM @Matriz m
 WHERE EXISTS (SELECT 1 FROM dbo.Rol r WHERE r.CodigoRol = m.CodigoRol)
   AND NOT EXISTS (
       SELECT 1 FROM dbo.RolPermiso rp
        WHERE rp.CodigoRol = m.CodigoRol AND rp.CodigoPermiso = m.CodigoPermiso
   );

-- Limpiar cualquier permiso de aprobación asignado indebidamente a roles no autorizados
DELETE up
  FROM dbo.UsuarioPermiso up
  JOIN dbo.Usuario u ON u.UsuarioId = up.UsuarioId
 WHERE up.CodigoPermiso IN (N'work_order.approve', N'asset.delete.approve')
   AND u.CodigoRol NOT IN (N'admin', N'jefe', N'lector');

DELETE up
  FROM dbo.UsuarioPermiso up
  JOIN dbo.Usuario u ON u.UsuarioId = up.UsuarioId
 WHERE up.CodigoPermiso = N'work_order.approve_quality'
   AND u.CodigoRol NOT IN (N'admin', N'calidad', N'lector');

-- Backfill idempotente: para usuarios NO personalizados, asegurar los nuevos permisos granulares de su rol
INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
SELECT u.UsuarioId, rp.CodigoPermiso
  FROM dbo.Usuario u
  JOIN dbo.RolPermiso rp ON rp.CodigoRol = u.CodigoRol
 WHERE u.PermisosPersonalizados = 0
   AND rp.CodigoPermiso IN (
       N'dashboard.export', N'area.manage', N'asset.export', N'asset.template_manage',
       N'catalog.manage', N'work_order.reopen', N'work_order.cancel',
       N'preventive.export', N'breakdown.export', N'employee.view', N'app_update.manage'
   )
   AND NOT EXISTS (
       SELECT 1 FROM dbo.UsuarioPermiso up
        WHERE up.UsuarioId = u.UsuarioId AND up.CodigoPermiso = rp.CodigoPermiso
   );
GO

-- 4. Actualizar SPs de autenticación y usuarios para soportar PermisosPersonalizados
CREATE OR ALTER PROCEDURE dbo.uspUsuarioObtenerParaLogin
    @Username NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.UsuarioId AS UserId,
           u.NombreUsuario AS Username,
           u.NombreCompleto AS DisplayName,
           u.CodigoRol AS RoleCode,
           u.PasswordSalt,
           u.PasswordHash,
           u.IteracionesPassword AS PasswordIterations,
           u.Deshabilitado AS Disabled,
           u.DebeCambiarPassword AS MustChangePassword,
           u.SolicitudReinicioPassword AS PasswordResetRequested,
           u.IntentosFallidos AS FailedLoginAttempts,
           u.BloqueadoHasta AS LockedUntil,
           u.EmpleadoId AS EmployeeId,
           u.PermisosPersonalizados AS HasCustomPermissions,
           (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
      FROM dbo.Usuario u
     WHERE u.NombreUsuario = @Username;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioObtenerTodos
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.UsuarioId AS UserId,
           u.NombreUsuario AS Username,
           u.NombreCompleto AS DisplayName,
           u.CodigoRol AS RoleCode,
           u.Deshabilitado AS Disabled,
           u.DebeCambiarPassword AS MustChangePassword,
           u.SolicitudReinicioPassword AS PasswordResetRequested,
           u.SolicitadoEn AS PasswordResetRequestedAt,
           u.CreadoEn AS CreatedAt,
           u.EmpleadoId AS EmployeeId,
           u.PermisosPersonalizados AS HasCustomPermissions,
           e.Puesto AS EmployeePosition,
           e.AreaId AS EmployeeAreaId,
           e.NombreArea AS EmployeeAreaName,
           (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
      FROM dbo.Usuario u
      LEFT JOIN dbo.Empleado e ON u.EmpleadoId = e.EmpleadoId
     ORDER BY u.NombreUsuario;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioObtenerPorId
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.UsuarioId AS UserId,
           u.NombreUsuario AS Username,
           u.NombreCompleto AS DisplayName,
           u.CodigoRol AS RoleCode,
           u.PasswordSalt,
           u.PasswordHash,
           u.IteracionesPassword AS PasswordIterations,
           u.Deshabilitado AS Disabled,
           u.DebeCambiarPassword AS MustChangePassword,
           u.SolicitudReinicioPassword AS PasswordResetRequested,
           u.SolicitadoEn AS PasswordResetRequestedAt,
           u.IntentosFallidos AS FailedLoginAttempts,
           u.BloqueadoHasta AS LockedUntil,
           u.CreadoEn AS CreatedAt,
           u.EmpleadoId AS EmployeeId,
           u.PermisosPersonalizados AS HasCustomPermissions,
           e.Puesto AS EmployeePosition,
           e.AreaId AS EmployeeAreaId,
           e.NombreArea AS EmployeeAreaName,
           (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
      FROM dbo.Usuario u
      LEFT JOIN dbo.Empleado e ON u.EmpleadoId = e.EmpleadoId
     WHERE u.UsuarioId = @UserId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioCrear
    @Username NVARCHAR(50),
    @DisplayName NVARCHAR(100),
    @RoleCode NVARCHAR(20),
    @PasswordSalt NVARCHAR(64),
    @PasswordHash NVARCHAR(128),
    @PasswordIterations INT = 20000,
    @MustChangePassword BIT = 1,
    @HasCustomPermissions BIT = 0,
    @Permissions dbo.TipoListaTexto READONLY,
    @EmployeeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE UPPER(NombreUsuario) = UPPER(LTRIM(RTRIM(@Username))))
        BEGIN
            RAISERROR(N'El nombre de usuario ya está en uso.', 16, 1);
        END;

        IF @EmployeeId IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Usuario WHERE EmpleadoId = @EmployeeId)
        BEGIN
            RAISERROR(N'El empleado seleccionado ya cuenta con un usuario asignado en el sistema.', 16, 1);
        END;

        INSERT INTO dbo.Usuario
            (NombreUsuario, NombreCompleto, CodigoRol, PasswordSalt, PasswordHash,
             IteracionesPassword, DebeCambiarPassword, SolicitudReinicioPassword, SolicitadoEn,
             IntentosFallidos, BloqueadoHasta, EmpleadoId, PermisosPersonalizados, CreadoEn, ActualizadoEn)
        VALUES
            (LTRIM(RTRIM(@Username)), LTRIM(RTRIM(@DisplayName)), @RoleCode, @PasswordSalt, @PasswordHash,
             @PasswordIterations, @MustChangePassword, 0, NULL,
             0, NULL, @EmployeeId, @HasCustomPermissions, SYSUTCDATETIME(), SYSUTCDATETIME());

        DECLARE @uid INT = SCOPE_IDENTITY();

        IF @HasCustomPermissions = 1
        BEGIN
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT DISTINCT @uid, p.Valor
              FROM @Permissions p
             WHERE p.Valor IS NOT NULL
               AND LTRIM(RTRIM(p.Valor)) <> N''
               AND EXISTS (SELECT 1 FROM dbo.Permiso cat WHERE cat.CodigoPermiso = p.Valor);
        END
        ELSE
        BEGIN
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT @uid, CodigoPermiso FROM dbo.RolPermiso WHERE CodigoRol = @RoleCode;
        END

        COMMIT TRANSACTION;

        SELECT u.UsuarioId AS UserId,
               u.NombreUsuario AS Username,
               u.NombreCompleto AS DisplayName,
               u.CodigoRol AS RoleCode,
               u.Deshabilitado AS Disabled,
               u.DebeCambiarPassword AS MustChangePassword,
               u.SolicitudReinicioPassword AS PasswordResetRequested,
               u.SolicitadoEn AS PasswordResetRequestedAt,
               u.CreadoEn AS CreatedAt,
               u.EmpleadoId AS EmployeeId,
               u.PermisosPersonalizados AS HasCustomPermissions,
               e.Puesto AS EmployeePosition,
               e.AreaId AS EmployeeAreaId,
               e.NombreArea AS EmployeeAreaName,
               (SELECT STRING_AGG(CodigoPermiso, ',') FROM dbo.UsuarioPermiso WHERE UsuarioId = u.UsuarioId) AS PermissionsCsv
          FROM dbo.Usuario u
          LEFT JOIN dbo.Empleado e ON u.EmpleadoId = e.EmpleadoId
         WHERE u.UsuarioId = @uid;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspUsuarioActualizar
    @UserId INT,
    @DisplayName NVARCHAR(100) = NULL,
    @NewRoleCode NVARCHAR(20) = NULL,
    @NewSalt NVARCHAR(64) = NULL,
    @NewHash NVARCHAR(128) = NULL,
    @NewIterations INT = NULL,
    @MustChangePassword BIT = NULL,
    @HasCustomPermissions BIT = 0,
    @Permissions dbo.TipoListaTexto READONLY,
    @EmployeeId INT = NULL,
    @Username NVARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE UsuarioId = @UserId)
        BEGIN
            RAISERROR(N'El usuario especificado no existe.', 16, 1);
        END;

        DECLARE @NuevoUsuario NVARCHAR(50) = UPPER(LTRIM(RTRIM(ISNULL(@Username, N''))));
        IF NULLIF(@NuevoUsuario, N'') IS NOT NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE UPPER(NombreUsuario) = @NuevoUsuario AND UsuarioId <> @UserId)
            BEGIN
                RAISERROR(N'Ya existe otro usuario con ese nombre de usuario.', 16, 1);
            END;
        END;

        IF @EmployeeId IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Usuario WHERE EmpleadoId = @EmployeeId AND UsuarioId <> @UserId)
        BEGIN
            RAISERROR(N'El empleado seleccionado ya está vinculado a otro usuario.', 16, 1);
        END;

        IF @NewSalt IS NOT NULL
        BEGIN
            UPDATE dbo.Usuario
               SET NombreUsuario          = COALESCE(NULLIF(@NuevoUsuario, N''), NombreUsuario),
                   NombreCompleto         = COALESCE(NULLIF(LTRIM(RTRIM(@DisplayName)), ''), NombreCompleto),
                   CodigoRol              = COALESCE(@NewRoleCode, CodigoRol),
                   PasswordSalt           = @NewSalt,
                   PasswordHash           = @NewHash,
                   IteracionesPassword    = COALESCE(@NewIterations, IteracionesPassword, 20000),
                   DebeCambiarPassword    = 1,
                   SolicitudReinicioPassword = 0,
                   SolicitadoEn           = NULL,
                   IntentosFallidos       = 0,
                   BloqueadoHasta         = NULL,
                   EmpleadoId             = COALESCE(@EmployeeId, EmpleadoId),
                   PermisosPersonalizados = CASE WHEN @HasCustomPermissions = 1 THEN 1 WHEN @NewRoleCode IS NOT NULL THEN 0 ELSE PermisosPersonalizados END,
                   ActualizadoEn          = SYSUTCDATETIME()
             WHERE UsuarioId = @UserId;

            UPDATE dbo.SolicitudReinicioPassword
               SET Estado = 'resolved'
             WHERE UsuarioId = @UserId AND Estado = 'pending';
        END
        ELSE
        BEGIN
            UPDATE dbo.Usuario
               SET NombreUsuario          = COALESCE(NULLIF(@NuevoUsuario, N''), NombreUsuario),
                   NombreCompleto         = COALESCE(NULLIF(LTRIM(RTRIM(@DisplayName)), ''), NombreCompleto),
                   CodigoRol              = COALESCE(@NewRoleCode, CodigoRol),
                   DebeCambiarPassword    = COALESCE(@MustChangePassword, DebeCambiarPassword),
                   EmpleadoId             = COALESCE(@EmployeeId, EmpleadoId),
                   PermisosPersonalizados = CASE WHEN @HasCustomPermissions = 1 THEN 1 WHEN @NewRoleCode IS NOT NULL THEN 0 ELSE PermisosPersonalizados END,
                   ActualizadoEn          = SYSUTCDATETIME()
             WHERE UsuarioId = @UserId;
        END

        IF @HasCustomPermissions = 1
        BEGIN
            DELETE FROM dbo.UsuarioPermiso WHERE UsuarioId = @UserId;
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT DISTINCT @UserId, p.Valor
              FROM @Permissions p
             WHERE p.Valor IS NOT NULL
               AND LTRIM(RTRIM(p.Valor)) <> N''
               AND EXISTS (SELECT 1 FROM dbo.Permiso cat WHERE cat.CodigoPermiso = p.Valor);
        END
        ELSE IF @NewRoleCode IS NOT NULL
        BEGIN
            DELETE FROM dbo.UsuarioPermiso WHERE UsuarioId = @UserId;
            INSERT INTO dbo.UsuarioPermiso (UsuarioId, CodigoPermiso)
            SELECT @UserId, CodigoPermiso FROM dbo.RolPermiso WHERE CodigoRol = @NewRoleCode;
        END

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.uspCatalogosObtener
AS
BEGIN
    SET NOCOUNT ON;
    -- 1. Roles
    SELECT CodigoRol, Nombre
      FROM dbo.Rol
     ORDER BY CASE CodigoRol
                WHEN 'admin' THEN 1
                WHEN 'jefe' THEN 2
                WHEN 'calidad' THEN 3
                WHEN 'jefe_area' THEN 4
                WHEN 'tecnico' THEN 5
                WHEN 'reportador' THEN 6
                WHEN 'lector' THEN 7
                ELSE 8 END;

    -- 2. Permisos
    SELECT CodigoPermiso
      FROM dbo.Permiso
     ORDER BY CodigoPermiso ASC;

    -- 3. Matriz Rol-Permiso
    SELECT CodigoRol, CodigoPermiso
      FROM dbo.RolPermiso
     ORDER BY CodigoRol, CodigoPermiso;

    -- 4. Puestos Activos
    SELECT PuestoId, Nombre, EsMantenimiento
      FROM dbo.Puesto
     WHERE Activo = 1
     ORDER BY Nombre ASC;

    -- 5. Unidades de Medida Activas
    SELECT UnidadMedidaId AS id, Codigo AS code, Nombre AS name
      FROM dbo.UnidadMedida
     WHERE Activo = 1
     ORDER BY Codigo ASC;

    -- 6. Atributos de Catálogo Activos
    SELECT a.AtributoId AS id, a.Nombre AS name, a.Descripcion AS description,
           a.UnidadMedidaIdDefecto AS defaultUnitId, u.Codigo AS defaultUnitCode
      FROM dbo.AtributoCatalogo a
      LEFT JOIN dbo.UnidadMedida u ON a.UnidadMedidaIdDefecto = u.UnidadMedidaId
     WHERE a.Activo = 1
     ORDER BY a.Nombre ASC;

    -- 7. Marcas Activas
    SELECT MarcaId AS id, Nombre AS name, Descripcion AS description
      FROM dbo.Marca
     WHERE Activo = 1
     ORDER BY Nombre ASC;
END;
GO

IF DATABASE_PRINCIPAL_ID('macsa_app') IS NOT NULL
BEGIN
    GRANT EXECUTE ON dbo.uspUsuarioObtenerParaLogin TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioObtenerTodos TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioObtenerPorId TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioCrear TO [macsa_app];
    GRANT EXECUTE ON dbo.uspUsuarioActualizar TO [macsa_app];
    GRANT EXECUTE ON dbo.uspCatalogosObtener TO [macsa_app];
END;
GO
PRINT N'[OK] Parche RBAC granular 2026-12-03 aplicado correctamente.';
GO
