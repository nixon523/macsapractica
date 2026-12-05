import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/widgets/app_badge.dart';
import '../../../../app/widgets/app_dialog.dart';
import '../../../../app/widgets/app_feedback.dart';
import '../../../../core/utils/upper_case_formatter.dart';
import '../../../employees/domain/entities/employee.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/entities/user_role.dart';
import '../viewmodels/auth_viewmodel.dart';
import '../viewmodels/user_list_viewmodel.dart';

enum _UserStatusFilter {
  active('Activos'),
  disabled('Deshabilitados'),
  pendingReset('Solicitudes');

  const _UserStatusFilter(this.label);
  final String label;
}

class UserListView extends StatefulWidget {
  const UserListView({super.key});

  @override
  State<UserListView> createState() => _UserListViewState();
}

class _UserListViewState extends State<UserListView> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _UserStatusFilter _statusFilter = _UserStatusFilter.active;
  UserRole? _roleFilter;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.trim().toLowerCase();
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<UserListViewModel>().loadAll();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (isError) {
      AppFeedback.showError(context, message);
    } else {
      AppFeedback.showSuccess(context, message);
    }
  }

  Future<void> _showCreateUserDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<UserListViewModel>(),
        child: const _UserFormDialog(),
      ),
    );
    if (result == true && mounted) {
      final vm = context.read<UserListViewModel>();
      if (vm.successMessage.isNotEmpty) {
        _showSnackBar(vm.successMessage);
      }
    }
  }

  Future<void> _showEditUserDialog(AppUser user) async {
    final currentUser = context.read<AuthViewModel>().currentUser;
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<UserListViewModel>(),
        child: _UserFormDialog(editUser: user, currentUserId: currentUser?.userId),
      ),
    );
    if (result == true && mounted) {
      final vm = context.read<UserListViewModel>();
      if (vm.successMessage.isNotEmpty) {
        _showSnackBar(vm.successMessage);
      }
    }
  }

  Future<void> _showResetPasswordDialog(AppUser user) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<UserListViewModel>(),
        child: _ResetPasswordDialog(user: user),
      ),
    );
    if (result == true && mounted) {
      final vm = context.read<UserListViewModel>();
      if (vm.successMessage.isNotEmpty) {
        _showSnackBar(vm.successMessage);
      }
    }
  }

  Future<void> _toggleDisabled(AppUser user) async {
    final currentUser = context.read<AuthViewModel>().currentUser;
    if (currentUser?.userId == user.userId) {
      _showSnackBar('No puedes deshabilitarte a ti mismo.', isError: true);
      return;
    }

    final action = user.disabled ? 'habilitar' : 'deshabilitar';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿${user.disabled ? 'Habilitar' : 'Deshabilitar'} cuenta?'),
        content: Text(
          '¿Estás seguro de que deseas $action al usuario '
          '"${user.displayName ?? user.username}" (@${user.username})?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: user.disabled
                  ? Theme.of(ctx).colorScheme.primary
                  : ctx.appColors.danger,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(user.disabled ? 'Habilitar Cuenta' : 'Deshabilitar Cuenta'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final vm = context.read<UserListViewModel>();
      final success = await vm.toggleDisabled(
        userId: user.userId,
        disabled: !user.disabled,
      );
      if (mounted) {
        if (success) {
          _showSnackBar(vm.successMessage);
        } else {
          _showSnackBar(vm.errorMessage, isError: true);
        }
      }
    }
  }

  List<AppUser> _filterUsers(List<AppUser> allUsers) {
    return allUsers.where((user) {
      if (_searchQuery.isNotEmpty) {
        final name = (user.displayName ?? '').toLowerCase();
        final username = user.username.toLowerCase();
        final roleLabel = user.role.label.toLowerCase();
        final matches = name.contains(_searchQuery) ||
            username.contains(_searchQuery) ||
            roleLabel.contains(_searchQuery);
        if (!matches) return false;
      }

      switch (_statusFilter) {
        case _UserStatusFilter.active:
          if (user.disabled) return false;
          break;
        case _UserStatusFilter.disabled:
          if (!user.disabled) return false;
          break;
        case _UserStatusFilter.pendingReset:
          if (!user.passwordResetRequested) return false;
          break;
      }

      if (_roleFilter != null && user.role != _roleFilter) {
        return false;
      }

      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final vm = context.watch<UserListViewModel>();
    final canManage = context.watch<AuthViewModel>().hasPermission('user.manage');

    if (vm.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (vm.errorMessage.isNotEmpty && vm.users.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 48, color: appColors.danger),
              const SizedBox(height: 12),
              Text(
                'Error al cargar usuarios: ${vm.errorMessage}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => vm.loadAll(),
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    final allUsers = vm.users;
    final pendingResetCount =
        allUsers.where((u) => u.passwordResetRequested && !u.disabled).length;
    final filteredUsers = _filterUsers(allUsers);

    return Scaffold(
      body: Column(
        children: [
          // Banner simple de alerta si hay solicitudes
          if (pendingResetCount > 0 && _statusFilter != _UserStatusFilter.pendingReset)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: appColors.warningContainer,
                border: Border(
                  bottom: BorderSide(
                    color: appColors.warning.withValues(alpha: 0.25),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: appColors.warning,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Hay $pendingResetCount solicitud(es) de restablecimiento de contraseña pendientes.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: appColors.onWarningContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _statusFilter = _UserStatusFilter.pendingReset);
                    },
                    child: const Text('Ver solicitudes', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),

          // Barra de Control Responsiva
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final isCompact = width < 600;
                final isMedium = width < 1100;

                final segmented = SegmentedButton<_UserStatusFilter>(
                  segments: [
                    const ButtonSegment(
                      value: _UserStatusFilter.active,
                      label: Text('Activos'),
                    ),
                    const ButtonSegment(
                      value: _UserStatusFilter.disabled,
                      label: Text('Deshabilitados'),
                    ),
                    ButtonSegment(
                      value: _UserStatusFilter.pendingReset,
                      label: Text(
                        pendingResetCount > 0
                            ? 'Solicitudes ($pendingResetCount)'
                            : 'Solicitudes',
                        style: TextStyle(
                          color: pendingResetCount > 0 &&
                                  _statusFilter != _UserStatusFilter.pendingReset
                              ? appColors.warning
                              : null,
                          fontWeight:
                              pendingResetCount > 0 ? FontWeight.bold : null,
                        ),
                      ),
                    ),
                  ],
                  selected: {_statusFilter},
                  onSelectionChanged: (set) => setState(() => _statusFilter = set.first),
                );

                final searchField = TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Buscar por nombre, usuario...',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () => _searchController.clear(),
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                  ),
                );

                Widget buildRoleDropdown({double? width}) {
                  final dropdown = DropdownButtonFormField<UserRole?>(
                    key: ValueKey(_roleFilter),
                    initialValue: _roleFilter,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Rol',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                    ),
                    items: [
                      const DropdownMenuItem<UserRole?>(
                        value: null,
                        child: Text(
                          'Todos los roles',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                      ...UserRole.values.map(
                        (role) => DropdownMenuItem<UserRole?>(
                          value: role,
                          child: Text(
                            role.label,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (role) => setState(() => _roleFilter = role),
                  );

                  return width != null
                      ? SizedBox(width: width, child: dropdown)
                      : dropdown;
                }

                final createBtn = canManage
                    ? FilledButton.icon(
                        onPressed: _showCreateUserDialog,
                        icon: const Icon(Icons.person_add, size: 18),
                        label: const Text('Crear Usuario'),
                      )
                    : null;

                final refreshBtn = IconButton(
                  icon: const Icon(Icons.refresh, size: 20),
                  tooltip: 'Actualizar usuarios y empleados',
                  onPressed: () => vm.loadAll(),
                );

                if (isCompact) {
                  final isVeryNarrow = width < 450;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: segmented,
                      ),
                      const SizedBox(height: 8),
                      searchField,
                      const SizedBox(height: 8),
                      if (isVeryNarrow) ...[
                        Row(
                          children: [
                            Expanded(child: buildRoleDropdown()),
                            const SizedBox(width: 4),
                            refreshBtn,
                          ],
                        ),
                        if (createBtn != null) ...[
                          const SizedBox(height: 8),
                          createBtn,
                        ],
                      ] else
                        Row(
                          children: [
                            Expanded(child: buildRoleDropdown()),
                            const SizedBox(width: 4),
                            refreshBtn,
                            if (createBtn != null) ...[
                              const SizedBox(width: 8),
                              createBtn,
                            ],
                          ],
                        ),
                    ],
                  );
                }

                if (isMedium) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: segmented,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: searchField),
                          const SizedBox(width: 8),
                          buildRoleDropdown(width: 200),
                          const SizedBox(width: 4),
                          refreshBtn,
                          if (createBtn != null) ...[
                            const SizedBox(width: 8),
                            createBtn,
                          ],
                        ],
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    segmented,
                    const SizedBox(width: 10),
                    Expanded(child: searchField),
                    const SizedBox(width: 8),
                    buildRoleDropdown(width: 220),
                    const SizedBox(width: 4),
                    refreshBtn,
                    if (createBtn != null) ...[
                      const SizedBox(width: 8),
                      createBtn,
                    ],
                  ],
                );
              },
            ),
          ),

          const Divider(height: 1),

          // Lista de Usuarios
          Expanded(
            child: filteredUsers.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No se encontraron usuarios con los filtros seleccionados.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.textTheme.bodySmall?.color),
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => vm.loadAll(),
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      itemCount: filteredUsers.length,
                      itemBuilder: (context, index) {
                        final user = filteredUsers[index];
                        return _SimpleUserTile(
                          user: user,
                          canManage: canManage,
                          onEdit: () => _showEditUserDialog(user),
                          onResetPassword: () => _showResetPasswordDialog(user),
                          onToggleDisabled: () => _toggleDisabled(user),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SimpleUserTile extends StatelessWidget {
  const _SimpleUserTile({
    required this.user,
    required this.canManage,
    required this.onEdit,
    required this.onResetPassword,
    required this.onToggleDisabled,
  });

  final AppUser user;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onResetPassword;
  final VoidCallback onToggleDisabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final isPendingReset = user.passwordResetRequested && !user.disabled;
    final isTempPass = user.mustChangePassword && !user.disabled && !isPendingReset;
    final isMobile = MediaQuery.sizeOf(context).width < 600;

    final avatar = CircleAvatar(
      radius: 18,
      backgroundColor: appColors.infoContainer,
      child: Text(
        user.username.isNotEmpty ? user.username[0].toUpperCase() : '?',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.primary,
        ),
      ),
    );

    final titleWidget = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 2,
      children: [
        Text(
          user.displayName?.isNotEmpty == true ? user.displayName! : user.username,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            decoration: user.disabled ? TextDecoration.lineThrough : null,
            color: user.disabled ? theme.textTheme.bodySmall?.color : null,
          ),
        ),
        Text(
          '@${user.username}',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12,
            color: theme.textTheme.bodySmall?.color,
          ),
        ),
      ],
    );

    final subtitleWidget = Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppBadge(
            label: 'Rol: ${user.role.label}',
            tone: AppBadgeTone.neutral,
            compact: true,
          ),
          if (user.employeePosition != null && user.employeePosition!.isNotEmpty)
            AppBadge(
              label:
                  '${user.employeePosition!}${user.employeeAreaName != null && user.employeeAreaName!.isNotEmpty ? ' (${user.employeeAreaName})' : ''}',
              tone: AppBadgeTone.neutral,
              compact: true,
            ),
          if (user.disabled)
            const AppBadge(
              label: 'Deshabilitado',
              tone: AppBadgeTone.danger,
              compact: true,
            )
          else if (isPendingReset)
            const AppBadge(
              label: 'Solicitó Clave',
              icon: Icons.key_outlined,
              tone: AppBadgeTone.warning,
              compact: true,
            )
          else if (isTempPass)
            const AppBadge(
              label: 'Clave Temporal',
              tone: AppBadgeTone.neutral,
              compact: true,
            )
          else
            Text(
              'Activo',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: appColors.success,
              ),
            ),
        ],
      ),
    );

    final editBtn = IconButton(
      icon: const Icon(Icons.edit_outlined, size: 18),
      tooltip: 'Editar',
      visualDensity: isMobile ? VisualDensity.compact : null,
      onPressed: onEdit,
    );

    final moreMenu = PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 18),
      padding: isMobile ? EdgeInsets.zero : const EdgeInsets.all(8.0),
      onSelected: (val) {
        if (val == 'reset') onResetPassword();
        if (val == 'toggle') onToggleDisabled();
      },
      itemBuilder: (_) => [
        if (user.passwordResetRequested)
          const PopupMenuItem(
            value: 'reset',
            child: Text('Restablecer clave temporal'),
          ),
        PopupMenuItem(
          value: 'toggle',
          child: Text(user.disabled ? 'Habilitar cuenta' : 'Deshabilitar cuenta'),
        ),
      ],
    );

    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.allMd,
        side: BorderSide(color: appColors.neutralBorder),
      ),
      child: isMobile
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      avatar,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            titleWidget,
                            subtitleWidget,
                          ],
                        ),
                      ),
                      if (canManage)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            editBtn,
                            moreMenu,
                          ],
                        ),
                    ],
                  ),
                  if (canManage && isPendingReset) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: theme.colorScheme.onPrimary,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                        onPressed: onResetPassword,
                        icon: const Icon(Icons.key, size: 15),
                        label: const Text('Atender', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ],
              ),
            )
          : ListTile(
              leading: avatar,
              title: titleWidget,
              subtitle: subtitleWidget,
              trailing: canManage
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isPendingReset) ...[
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: theme.colorScheme.primary,
                              foregroundColor: theme.colorScheme.onPrimary,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            ),
                            onPressed: onResetPassword,
                            icon: const Icon(Icons.key, size: 14),
                            label: const Text('Atender', style: TextStyle(fontSize: 11.5)),
                          ),
                          const SizedBox(width: 4),
                        ],
                        editBtn,
                        moreMenu,
                      ],
                    )
                  : null,
            ),
    );
  }
}

class _ResetPasswordDialog extends StatefulWidget {
  const _ResetPasswordDialog({required this.user});

  final AppUser user;

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  final _passwordController = TextEditingController();
  bool _obscure = false;

  @override
  void initState() {
    super.initState();
    _generatePassword();
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  void _generatePassword() {
    final rand = Random();
    final num = 1000 + rand.nextInt(9000);
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    final code = chars[rand.nextInt(chars.length)] +
        chars[rand.nextInt(chars.length)];
    setState(() {
      _passwordController.text = 'MACSA#$num-$code';
    });
  }

  void _copyToClipboard() {
    Clipboard.setData(ClipboardData(text: _passwordController.text));
    AppFeedback.showInfo(
      context,
      'Contraseña temporal copiada al portapapeles.',
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _submit() async {
    final pass = _passwordController.text.trim();
    if (pass.length < 8) {
      AppFeedback.showError(
        context,
        'La contraseña debe tener al menos 8 caracteres.',
      );
      return;
    }

    final vm = context.read<UserListViewModel>();
    final success = await vm.resetPasswordTemporary(
      userId: widget.user.userId,
      temporaryPassword: pass,
    );

    if (!mounted) return;

    if (success) {
      Navigator.pop(context, true);
      _showSuccessInfoDialog(pass);
    } else {
      AppFeedback.showError(
        context,
        vm.errorMessage.isNotEmpty
            ? vm.errorMessage
            : 'Error al asignar la contraseña temporal.',
      );
    }
  }

  void _showSuccessInfoDialog(String pass) {
    showDialog(
      context: context,
      builder: (ctx) {
        final appColors = ctx.appColors;
        return AlertDialog(
          title: const Text('Contraseña Asignada con Éxito'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Contraseña temporal para @${widget.user.username}:'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: appColors.neutralSurface,
                  borderRadius: AppRadius.allMd,
                  border: Border.all(color: appColors.neutralBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        pass,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy, size: 18),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: pass));
                        AppFeedback.showInfo(
                          ctx,
                          'Copiada al portapapeles.',
                          duration: const Duration(seconds: 2),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Aceptar'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final vm = context.watch<UserListViewModel>();

    return AppDialog(
      maxWidth: 400,
      title: Text('Restablecer Clave: @${widget.user.username}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Genera o escribe una clave temporal para el usuario. Al iniciar sesión se le exigirá cambiarla.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscure,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [UpperCaseTextFormatter()],
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Contraseña Temporal *',
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: _generatePassword,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Generar'),
              ),
              OutlinedButton.icon(
                onPressed: _copyToClipboard,
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copiar'),
              ),
            ],
          ),
          if (vm.errorMessage.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              vm.errorMessage,
              style: TextStyle(color: appColors.danger, fontSize: 12),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: vm.isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: vm.isSaving ? null : _submit,
          child: vm.isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : const Text('Asignar Clave'),
        ),
      ],
    );
  }
}

/// Mapa de permisos agrupados por módulo para mostrar en checkboxes.
const _permissionGroups = <String, List<({String code, String label})>>{
  'Dashboard y Reportería Ejecutiva': [
    (code: AppPermissions.dashboardView, label: 'Ver Dashboard e Indicadores'),
    (
      code: AppPermissions.dashboardExport,
      label: 'Exportar Reportes Ejecutivos (PDF / Excel)'
    ),
  ],
  'Operación OEE y Analítica': [
    (
      code: AppPermissions.operationReportView,
      label: 'Ver Reportes de Operación y Analítica OEE'
    ),
    (
      code: AppPermissions.operationReportEdit,
      label: 'Registrar / Editar Reportes de Operación Diaria'
    ),
  ],
  'Áreas, Activos y Catálogos': [
    (code: AppPermissions.areaManage, label: 'Crear, Editar y Eliminar Áreas'),
    (code: AppPermissions.assetView, label: 'Ver Activos y Árbol Jerárquico'),
    (
      code: AppPermissions.assetCreate,
      label: 'Crear Activos y Clonar / Usar Plantillas'
    ),
    (code: AppPermissions.assetEdit, label: 'Editar Activos y Equipos de Proceso'),
    (code: AppPermissions.assetExport, label: 'Exportar Inventario de Activos (PDF / Excel)'),
    (code: AppPermissions.assetTransfer, label: 'Traspasar / Reactivar Activos'),
    (
      code: AppPermissions.assetTemplateManage,
      label: 'Guardar y Eliminar Plantillas de Activos'
    ),
    (
      code: AppPermissions.catalogManage,
      label: 'Gestionar Catálogos (Marcas, Unidades y Atributos)'
    ),
    (code: AppPermissions.assetDeleteRequest, label: 'Solicitar Baja de Activos'),
    (
      code: AppPermissions.assetDeleteApprove,
      label: 'Aprobar / Rechazar Bajas (Jefe Mtto / Gerente / Admin)'
    ),
  ],
  'Órdenes de Trabajo': [
    (code: AppPermissions.workOrderView, label: 'Ver Órdenes de Trabajo'),
    (code: AppPermissions.workOrderCreate, label: 'Crear / Editar Detalles de OTs'),
    (
      code: AppPermissions.workOrderExecute,
      label: 'Ejecutar OTs (Iniciar / Enviar a Revisión)'
    ),
    (code: AppPermissions.workOrderPause, label: 'Pausar Órdenes de Trabajo'),
    (
      code: AppPermissions.workOrderReschedule,
      label: 'Reprogramar Órdenes de Trabajo'
    ),
    (
      code: AppPermissions.workOrderApprove,
      label: 'Aprobar Cierre de OT · Mtto (Jefe Mtto / Gerente / Admin)'
    ),
    (
      code: AppPermissions.workOrderApproveQuality,
      label: 'Aprobar Cierre de OT · Calidad (Calidad / Gerente / Admin)'
    ),
    (code: AppPermissions.workOrderReopen, label: 'Reabrir / Devolver OT a Ejecución'),
    (code: AppPermissions.workOrderCancel, label: 'Cancelar Órdenes de Trabajo'),
    (code: AppPermissions.workOrderPrint, label: 'Imprimir / Exportar OTs (PDF / Excel)'),
  ],
  'Planes Preventivos': [
    (code: AppPermissions.preventiveView, label: 'Ver Planes Preventivos'),
    (
      code: AppPermissions.preventiveManage,
      label: 'Crear / Editar / Pausar Preventivos y Generar OTs'
    ),
    (
      code: AppPermissions.preventiveExport,
      label: 'Exportar Reportes Preventivos (PDF / Excel)'
    ),
  ],
  'Kardex': [
    (code: AppPermissions.kardexView, label: 'Ver Bitácora Kardex'),
  ],
  'Averías': [
    (code: AppPermissions.breakdownReport, label: 'Reportar Averías y Ver Mis Reportes'),
    (code: AppPermissions.breakdownView, label: 'Ver Bandeja General de Averías'),
    (
      code: AppPermissions.breakdownManage,
      label: 'Gestionar Averías (Generar OT / Resolver / Rechazar)'
    ),
    (
      code: AppPermissions.breakdownExport,
      label: 'Exportar Reportes de Averías (PDF / Excel)'
    ),
  ],
  'Personal y Administración': [
    (code: AppPermissions.employeeView, label: 'Ver Empleados y Puestos'),
    (code: AppPermissions.employeeManage, label: 'Crear / Editar Empleados y Puestos'),
    (
      code: AppPermissions.userManage,
      label: 'Gestionar Usuarios, Permisos y Reinicios de Clave'
    ),
    (
      code: AppPermissions.appUpdateManage,
      label: 'Publicar Actualizaciones Android (APK)'
    ),
  ],
};

class _UserFormDialog extends StatefulWidget {
  const _UserFormDialog({this.editUser, this.currentUserId});

  final AppUser? editUser;
  final String? currentUserId;

  @override
  State<_UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends State<_UserFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _usernameController;
  late final TextEditingController _displayNameController;
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  late UserRole _selectedRole;
  late Set<String> _selectedPermissions;
  Employee? _selectedEmployee;
  bool _obscurePassword = true;
  bool _permissionsExpanded = false;

  bool get isEditing => widget.editUser != null;

  @override
  void initState() {
    super.initState();
    _usernameController = TextEditingController(
      text: widget.editUser?.username ?? '',
    );
    _displayNameController = TextEditingController(
      text: widget.editUser?.displayName ?? '',
    );
    _selectedRole = widget.editUser?.role ?? UserRole.reportador;

    if (isEditing) {
      final user = widget.editUser!;
      _selectedPermissions = (user.hasCustomPermissions || user.permissions.isNotEmpty)
          ? Set<String>.from(user.permissions)
          : Set<String>.from(_selectedRole.defaultPermissions);
      _selectedPermissions.removeWhere(
        (p) => !AppPermissions.isAllowedForRole(_selectedRole, p),
      );
    } else {
      _selectedPermissions = Set<String>.from(_selectedRole.defaultPermissions);
    }

    if (!isEditing) {
      final rand = Random();
      final num = 1000 + rand.nextInt(9000);
      _passwordController.text = 'MACSA#$num';
      _confirmPasswordController.text = 'MACSA#$num';
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _displayNameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _onRoleChanged(UserRole? newRole) {
    if (newRole == null || newRole == _selectedRole) return;
    setState(() {
      _selectedRole = newRole;
      _selectedPermissions = Set<String>.from(newRole.defaultPermissions);
    });
  }

  String _cleanAccents(String input) {
    return input
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll('Á', 'A')
        .replaceAll('É', 'E')
        .replaceAll('Í', 'I')
        .replaceAll('Ó', 'O')
        .replaceAll('Ú', 'U')
        .replaceAll('Ñ', 'N');
  }

  String _suggestUsername(String fullName, List<AppUser> existingUsers) {
    final cleaned = _cleanAccents(fullName).trim();
    // Ignorar títulos comunes (Ing., Lic., Tec., etc.)
    final words = cleaned
        .split(RegExp(r'\s+'))
        .where((w) {
          final lw = w.toLowerCase().replaceAll('.', '');
          return lw.isNotEmpty &&
              !{'ing', 'lic', 'tec', 'sr', 'sra', 'dr', 'de', 'del', 'la', 'los'}
                  .contains(lw);
        })
        .toList();

    String base;
    if (words.length >= 2) {
      base = '${words.first[0]}${words[1]}';
    } else if (words.isNotEmpty) {
      base = words.first;
    } else {
      base = 'USUARIO';
    }

    base = base.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (base.isEmpty) base = 'USUARIO';

    final existingLower =
        existingUsers.map((u) => u.username.toLowerCase()).toSet();
    if (!existingLower.contains(base.toLowerCase())) return base;

    int suffix = 2;
    while (existingLower.contains('$base$suffix'.toLowerCase())) {
      suffix++;
    }
    return '$base$suffix';
  }

  void _onEmployeeSelected(Employee emp, List<AppUser> existingUsers) {
    final suggestedRole = UserRole.suggestFromPosition(
      emp.position,
      isMaintenance: emp.isMaintenance,
    );
    setState(() {
      _selectedEmployee = emp;
      _displayNameController.text = emp.fullName;
      if (!isEditing) {
        _usernameController.text = _suggestUsername(emp.fullName, existingUsers);
      }
      _selectedRole = suggestedRole;
      _selectedPermissions = Set<String>.from(suggestedRole.defaultPermissions);
    });
  }

  Future<void> _openEmployeePicker(UserListViewModel vm) async {
    if (vm.employees.isEmpty) {
      await vm.loadAll();
    }
    if (!mounted) return;
    final picked = await showDialog<Employee>(
      context: context,
      builder: (ctx) => _UserEmployeeSearchDialog(
        employees: vm.employees,
        users: vm.users,
        selectedEmployeeId: _selectedEmployee?.id,
      ),
    );
    if (picked != null && mounted) {
      _onEmployeeSelected(picked, vm.users);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final vm = context.read<UserListViewModel>();
    bool success;

    final defaults = _selectedRole.defaultPermissions;
    final matchesDefaults = _selectedPermissions.length == defaults.length &&
        _selectedPermissions.containsAll(defaults);
    final sanitizedPermissions = _selectedPermissions
        .where((p) => AppPermissions.isAllowedForRole(_selectedRole, p))
        .toSet();

    if (isEditing) {
      final newPassword = _passwordController.text.isNotEmpty
          ? _passwordController.text
          : null;
      success = await vm.updateUser(
        userId: widget.editUser!.userId,
        username: _usernameController.text.trim().toUpperCase(),
        displayName: _displayNameController.text.trim(),
        role: _selectedRole,
        newPassword: newPassword,
        permissions: sanitizedPermissions,
        hasCustomPermissions: !matchesDefaults,
        employeeId: _selectedEmployee?.id ?? widget.editUser!.employeeId,
      );
    } else {
      success = await vm.createUser(
        username: _usernameController.text.trim(),
        displayName: _displayNameController.text.trim(),
        password: _passwordController.text,
        role: _selectedRole,
        permissions: sanitizedPermissions,
        hasCustomPermissions: !matchesDefaults,
        employeeId: _selectedEmployee?.id,
      );
    }

    if (!mounted) return;

    if (success) {
      Navigator.pop(context, true);
    } else {
      AppFeedback.showError(
        context,
        vm.errorMessage.isNotEmpty
            ? vm.errorMessage
            : 'Error al procesar el usuario.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<UserListViewModel>();
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final isAdmin = _selectedRole == UserRole.admin;
    final roleDefaults = _selectedRole.defaultPermissions;

    // Resolver empleado vinculado si estamos editando
    final linkedEmp = _selectedEmployee ??
        (widget.editUser?.employeeId != null
            ? vm.employees
                .where((e) => e.id == widget.editUser!.employeeId)
                .firstOrNull
            : null);

    return AppDialog(
      maxWidth: 540,
      title: Text(isEditing ? 'Editar Usuario' : 'Crear Nuevo Usuario'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
                // --- Vincular con Empleado del Catálogo ---
                if (!isEditing || linkedEmp == null) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: appColors.neutralSurface,
                      borderRadius: AppRadius.allMd,
                      border: Border.all(
                        color: _selectedEmployee != null
                            ? theme.colorScheme.primary.withValues(alpha: 0.5)
                            : appColors.neutralBorder,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.badge_outlined,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Importar desde Catálogo de Empleados (Opcional)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.refresh,
                                size: 16,
                                color: theme.colorScheme.primary,
                              ),
                              tooltip: 'Recargar catálogo de empleados',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () => vm.loadAll(),
                            ),
                            const SizedBox(width: 6),
                            if (_selectedEmployee != null)
                              InkWell(
                                onTap: () =>
                                    setState(() => _selectedEmployee = null),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(
                                    'Desvincular',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: appColors.danger,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => _openEmployeePicker(vm),
                          borderRadius: AppRadius.allSm,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: AppRadius.allSm,
                              border: Border.all(color: appColors.neutralBorder),
                            ),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final isNarrow = MediaQuery.sizeOf(context).width < 420 || constraints.maxWidth < 340;
                                final empInfo = _selectedEmployee == null
                                    ? Text(
                                        vm.employees.isEmpty
                                            ? 'Toca para cargar empleados del catálogo...'
                                            : 'Seleccionar empleado para auto-asignar nombre y rol...',
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          fontSize: 12.5,
                                        ),
                                      )
                                    : Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _selectedEmployee!.fullName,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            '${_selectedEmployee!.position} · ${_selectedEmployee!.areaName?.isNotEmpty == true ? _selectedEmployee!.areaName! : 'Taller Central'}',
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      );
                                final searchBtn = OutlinedButton(
                                  onPressed: () => _openEmployeePicker(vm),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: theme.colorScheme.onSurface,
                                    side: BorderSide(color: appColors.neutralBorder),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                  child: Text(
                                    _selectedEmployee != null
                                        ? 'Cambiar'
                                        : 'Buscar Empleado',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                );

                                if (isNarrow) {
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      empInfo,
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: searchBtn,
                                      ),
                                    ],
                                  );
                                }

                                return Row(
                                  children: [
                                    Expanded(child: empInfo),
                                    const SizedBox(width: 8),
                                    searchBtn,
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: appColors.neutralSurface,
                      borderRadius: AppRadius.allMd,
                      border: Border.all(color: appColors.neutralBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.badge_outlined,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Empleado vinculado: ${linkedEmp.fullName} (${linkedEmp.position})',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                TextFormField(
                  controller: _usernameController,
                  decoration: InputDecoration(
                    labelText: 'Nombre de Usuario *',
                    hintText: 'Ej: CHERNANDEZ',
                    helperText: isEditing
                        ? 'Puedes modificar el nombre de usuario (debe ser único).'
                        : null,
                  ),
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'El nombre de usuario es obligatorio.';
                    }
                    if (value.trim().length < 3) {
                      return 'El nombre de usuario debe tener al menos 3 caracteres.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _displayNameController,
                  decoration: const InputDecoration(
                    labelText: 'Nombre Completo',
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: isEditing
                        ? 'Nueva Contraseña (opcional)'
                        : 'Contraseña Temporal Inicial *',
                    suffixIcon: IconButton(
                      icon: Icon(_obscurePassword
                          ? Icons.visibility_off
                          : Icons.visibility),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  validator: (value) {
                    if (!isEditing && (value == null || value.isEmpty)) {
                      return 'La contraseña es obligatoria.';
                    }
                    if (value != null &&
                        value.isNotEmpty &&
                        value.length < 8) {
                      return 'La contraseña debe tener al menos 8 caracteres.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<UserRole>(
                  key: ValueKey(_selectedRole),
                  initialValue: _selectedRole,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Rol del Usuario *',
                  ),
                  items: UserRole.values.map((role) {
                    return DropdownMenuItem(
                      value: role,
                      child: Text(
                        role.label,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    );
                  }).toList(),
                  onChanged: _onRoleChanged,
                ),
                const SizedBox(height: 8),

                // Descripción breve del Rol seleccionado
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: appColors.neutralSurface,
                    borderRadius: AppRadius.allMd,
                    border: Border.all(color: appColors.neutralBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedRole.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // --- Sección de Permisos con Checkboxes ---
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadius.allMd,
                    side: BorderSide(color: appColors.neutralBorder),
                  ),
                  child: Column(
                    children: [
                      InkWell(
                        onTap: () => setState(
                            () => _permissionsExpanded = !_permissionsExpanded),
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(AppRadius.md)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Row(
                            children: [
                              Icon(
                                _permissionsExpanded
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Permisos Detallados',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14),
                                ),
                              ),
                              Text(
                                isAdmin
                                    ? 'Acceso Total'
                                    : '${_selectedPermissions.length} activo(s)',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (isAdmin && _permissionsExpanded)
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'El Administrador tiene acceso total y exclusivo a todos los módulos del sistema.',
                            style: TextStyle(
                              fontSize: 12,
                              color: appColors.success,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      if (_permissionsExpanded && !isAdmin)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'Puedes activar o desactivar cualquier permiso, incluidos los del rol base.',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 11,
                                      ),
                                    ),
                                    if (!(_selectedPermissions.length == roleDefaults.length &&
                                        _selectedPermissions.containsAll(roleDefaults)))
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _selectedPermissions =
                                                Set<String>.from(roleDefaults);
                                          });
                                        },
                                        icon: const Icon(Icons.restart_alt, size: 15),
                                        label: const Text(
                                          'Restablecer del rol',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              ..._permissionGroups.entries.map((group) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        12, 6, 12, 0),
                                    child: Text(
                                      group.key,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                  ...group.value.map((perm) {
                                    final isFromRole =
                                        roleDefaults.contains(perm.code);
                                    final isAllowedForRole =
                                        AppPermissions.isAllowedForRole(
                                            _selectedRole, perm.code);
                                    final isChecked = isAllowedForRole &&
                                        _selectedPermissions
                                            .contains(perm.code);
                                    final isRemovedFromRole =
                                        isFromRole && !isChecked;
                                    final isExtra =
                                        !isFromRole && isChecked;

                                    String? badgeText;
                                    AppBadgeTone badgeTone = AppBadgeTone.neutral;
                                    if (!isAllowedForRole) {
                                      badgeText = perm.code ==
                                              AppPermissions.workOrderApproveQuality
                                          ? 'Solo Calidad / Gerente / Admin'
                                          : 'Solo Jefe / Gerente / Admin';
                                      badgeTone = AppBadgeTone.neutral;
                                    } else if (isRemovedFromRole) {
                                      badgeText = 'Quitado del rol';
                                      badgeTone = AppBadgeTone.neutral;
                                    } else if (isFromRole) {
                                      badgeText = 'Del Rol';
                                      badgeTone = AppBadgeTone.primary;
                                    } else if (isExtra) {
                                      badgeText = 'Extra';
                                      badgeTone = AppBadgeTone.neutral;
                                    }

                                    return CheckboxListTile(
                                      title: Text(
                                        perm.label,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: !isAllowedForRole
                                              ? theme.disabledColor
                                              : null,
                                          decoration: isRemovedFromRole
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                      subtitle: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            perm.code,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              fontSize: 10,
                                              fontFamily: 'monospace',
                                            ),
                                          ),
                                          if (badgeText != null) ...[
                                            const SizedBox(height: 4),
                                            Wrap(
                                              children: [
                                                AppBadge(
                                                  label: badgeText,
                                                  tone: badgeTone,
                                                  compact: true,
                                                ),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                      value: isChecked,
                                      dense: true,
                                      visualDensity: VisualDensity.compact,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      onChanged: !isAllowedForRole
                                          ? null
                                          : (val) {
                                              setState(() {
                                                if (val == true) {
                                                  _selectedPermissions
                                                      .add(perm.code);
                                                } else {
                                                  _selectedPermissions
                                                      .remove(perm.code);
                                                }
                                              });
                                            },
                                    );
                                  }),
                                  if (group.key != _permissionGroups.keys.last)
                                    const Divider(
                                        height: 1, indent: 12, endIndent: 12),
                                ],
                              );
                            }),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),

                if (vm.errorMessage.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    vm.errorMessage,
                    style: TextStyle(
                      color: appColors.danger,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
      ),
      actions: [
        TextButton(
          onPressed: vm.isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: vm.isSaving ? null : _submit,
          child: vm.isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : Text(isEditing ? 'Guardar' : 'Crear'),
        ),
      ],
    );
  }
}

/// Buscador de Empleados para vincular al crear una cuenta de usuario.
class _UserEmployeeSearchDialog extends StatefulWidget {
  const _UserEmployeeSearchDialog({
    required this.employees,
    required this.users,
    required this.selectedEmployeeId,
  });

  final List<Employee> employees;
  final List<AppUser> users;
  final int? selectedEmployeeId;

  @override
  State<_UserEmployeeSearchDialog> createState() =>
      _UserEmployeeSearchDialogState();
}

class _UserEmployeeSearchDialogState extends State<_UserEmployeeSearchDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _clean(String s) => s
      .toLowerCase()
      .trim()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;
    final cleanQ = _clean(_query);
    final vm = context.watch<UserListViewModel>();
    final employeeList = vm.employees.isNotEmpty ? vm.employees : widget.employees;
    final userList = vm.users.isNotEmpty ? vm.users : widget.users;

    final linkedUserByEmpId = <int, AppUser>{
      for (final u in userList)
        if (u.employeeId != null) u.employeeId!: u,
    };

    final filtered = employeeList.where((e) {
      if (cleanQ.isEmpty) return true;
      return _clean(e.fullName).contains(cleanQ) ||
          _clean(e.position).contains(cleanQ) ||
          _clean(e.areaName ?? '').contains(cleanQ);
    }).toList();

    final isMobile = MediaQuery.sizeOf(context).width < 600;

    return Dialog(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.allLg,
        side: BorderSide(color: appColors.neutralBorder),
      ),
      backgroundColor: theme.colorScheme.surface,
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 580),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: appColors.infoContainer,
                      borderRadius: AppRadius.allMd,
                    ),
                    child: Icon(
                      Icons.badge_outlined,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Seleccionar Empleado',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Auto-completa nombre, usuario y sugiere el rol según su cargo',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    tooltip: 'Recargar empleados',
                    onPressed: () => context.read<UserListViewModel>().loadAll(),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre, puesto o área...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  fillColor: appColors.neutralSurface,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                ),
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No se encontraron empleados para "$_query"',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (ctx, idx) {
                        final emp = filtered[idx];
                        final existingUser = linkedUserByEmpId[emp.id];
                        final hasUser = existingUser != null;
                        final suggestedRole = UserRole.suggestFromPosition(
                          emp.position,
                          isMaintenance: emp.isMaintenance,
                        );

                        return ListTile(
                          enabled: !hasUser,
                          onTap: hasUser
                              ? null
                              : () => Navigator.of(context).pop(emp),
                          leading: CircleAvatar(
                            radius: 18,
                            backgroundColor: hasUser
                                ? appColors.neutralSurface
                                : appColors.infoContainer,
                            child: Icon(
                              emp.isMaintenance
                                  ? Icons.engineering_outlined
                                  : Icons.person_outline,
                              size: 18,
                              color: hasUser
                                  ? theme.disabledColor
                                  : theme.colorScheme.primary,
                            ),
                          ),
                          title: Text(
                            emp.fullName,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: hasUser ? theme.disabledColor : null,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${emp.position} · ${emp.areaName?.isNotEmpty == true ? emp.areaName! : 'Taller Central'}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              if (hasUser)
                                Text(
                                  'Ya cuenta con usuario: @${existingUser.username}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: appColors.warning,
                                  ),
                                )
                              else
                                Text(
                                  'Rol sugerido: ${suggestedRole.label}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                            ],
                          ),
                          trailing: hasUser
                              ? Icon(
                                  Icons.lock_outline,
                                  size: 18,
                                  color: theme.disabledColor,
                                )
                              : (widget.selectedEmployeeId == emp.id
                                  ? Icon(
                                      Icons.check_circle,
                                      color: theme.colorScheme.primary,
                                    )
                                  : const Icon(Icons.chevron_right, size: 18)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
