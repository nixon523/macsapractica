import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/widgets/app_badge.dart';
import '../../../../app/widgets/app_feedback.dart';
import '../../domain/entities/user_session_overview.dart';
import '../viewmodels/session_control_viewmodel.dart';

class SessionControlView extends StatefulWidget {
  const SessionControlView({super.key});

  @override
  State<SessionControlView> createState() => _SessionControlViewState();
}

class _SessionControlViewState extends State<SessionControlView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  SessionControlViewModel? _vm;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final vm = context.read<SessionControlViewModel>();
      _searchCtrl.text = vm.searchQuery;
      vm.load();
      vm.startPolling();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _vm = context.read<SessionControlViewModel>();
  }

  @override
  void dispose() {
    _vm?.stopPolling();
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustomDateRange(SessionControlViewModel vm) async {
    final now = DateTime.now();
    final initialRange = DateTimeRange(
      start: vm.customStart ?? DateTime(now.year, now.month, 1),
      end: vm.customEnd ?? now,
    );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: initialRange,
      helpText: 'Seleccionar rango de fechas',
      cancelText: 'Cancelar',
      confirmText: 'Aplicar',
      saveText: 'Aplicar',
    );
    if (picked != null && mounted) {
      await vm.setCustomRange(picked.start, picked.end);
    }
  }

  Future<void> _confirmForceClose(
    SessionControlViewModel vm,
    UserSessionRecord session,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.allLg),
        title: const Text('Cerrar sesión remotamente'),
        content: Text(
          '¿Deseas finalizar la sesión activa de ${session.effectiveName} (@${session.username}) en ${session.deviceSummary}?\n\nEl usuario será desconectado en su próxima acción.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await vm.forceClose(session.sessionId);
      if (!mounted) return;
      if (ok) {
        AppFeedback.showSuccess(
          context,
          'Sesión de ${session.effectiveName} cerrada correctamente.',
        );
      } else {
        AppFeedback.showWarning(
          context,
          vm.errorMessage.isNotEmpty
              ? vm.errorMessage
              : 'La sesión ya no se encontraba activa.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<SessionControlViewModel>();
    final theme = Theme.of(context);
    final appColors = context.appColors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 620;
        final horizontalPad = isMobile ? 12.0 : 20.0;

        return NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverToBoxAdapter(
              child: Container(
                color: theme.colorScheme.surface,
                padding: EdgeInsets.fromLTRB(
                  horizontalPad,
                  14,
                  horizontalPad,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildToolbar(context, vm, isMobile: isMobile),
                    const SizedBox(height: 12),
                    _buildSummaryStrip(
                      context,
                      vm,
                      maxWidth: math.max(
                        200.0,
                        constraints.maxWidth - (horizontalPad * 2),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TabBar(
                      controller: _tabController,
                      isScrollable: constraints.maxWidth < 560,
                      tabAlignment: constraints.maxWidth < 560
                          ? TabAlignment.start
                          : TabAlignment.fill,
                      tabs: [
                        Tab(
                          text:
                              'Conectados (${vm.filteredActiveSessions.length})',
                        ),
                        Tab(
                          text:
                              'Ranking de Uso (${vm.filteredUsageRanking.length})',
                        ),
                        Tab(
                          text:
                              'Historial (${vm.filteredSessionHistory.length})',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Divider(height: 1, color: appColors.neutralBorder),
            ),
            if (vm.errorMessage.isNotEmpty)
              SliverToBoxAdapter(
                child: Container(
                  color: appColors.dangerContainer,
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPad,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 18,
                        color: appColors.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          vm.errorMessage,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: appColors.onDangerContainer,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => vm.load(),
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          body: vm.isLoading && vm.lastUpdatedAt == null
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildActiveSessionsTab(
                      context,
                      vm,
                      horizontalPad: horizontalPad,
                    ),
                    _buildUsageRankingTab(
                      context,
                      vm,
                      horizontalPad: horizontalPad,
                    ),
                    _buildHistoryTab(context, vm, horizontalPad: horizontalPad),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    SessionControlViewModel vm, {
    required bool isMobile,
  }) {
    final searchField = TextField(
      key: const ValueKey('session_search_input'),
      controller: _searchCtrl,
      onChanged: vm.setSearchQuery,
      decoration: InputDecoration(
        hintText: 'Buscar por usuario, rol, dispositivo o IP...',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: vm.searchQuery.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 18),
                tooltip: 'Limpiar búsqueda',
                onPressed: () {
                  _searchCtrl.clear();
                  vm.setSearchQuery('');
                },
              )
            : null,
        isDense: true,
      ),
    );

    final periodChips = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final preset in const [
          SessionPeriodPreset.today,
          SessionPeriodPreset.last7Days,
          SessionPeriodPreset.thisMonth,
          SessionPeriodPreset.all,
        ])
          ChoiceChip(
            label: Text(preset.label),
            selected: vm.periodPreset == preset,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => vm.setPeriodPreset(preset),
          ),
        ActionChip(
          avatar: Icon(
            Icons.date_range_outlined,
            size: 16,
            color: vm.periodPreset == SessionPeriodPreset.custom
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          label: Text(
            vm.periodPreset == SessionPeriodPreset.custom &&
                    vm.customStart != null &&
                    vm.customEnd != null
                ? '${_fmtDay(vm.customStart!)} - ${_fmtDay(vm.customEnd!)}'
                : 'Rango',
          ),
          visualDensity: VisualDensity.compact,
          onPressed: () => _pickCustomDateRange(vm),
        ),
        IconButton(
          tooltip: 'Actualizar ahora',
          visualDensity: VisualDensity.compact,
          onPressed: vm.isLoading ? null : () => vm.load(),
          icon: vm.isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh, size: 20),
        ),
      ],
    );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [searchField, const SizedBox(height: 8), periodChips],
      );
    }

    return Row(
      children: [
        Expanded(flex: 5, child: searchField),
        const SizedBox(width: 12),
        Flexible(
          flex: 7,
          child: Align(alignment: Alignment.centerRight, child: periodChips),
        ),
      ],
    );
  }

  Widget _buildSummaryStrip(
    BuildContext context,
    SessionControlViewModel vm, {
    required double maxWidth,
  }) {
    final appColors = context.appColors;
    final theme = Theme.of(context);
    final topUser = vm.overview.topUser;

    final cards = [
      _SummaryMetricCard(
        label: 'En línea', //menor a 3 minutos
        value: '${vm.overview.onlineCount}',
        subtitle: 'Actividad reciente',
        dotColor: appColors.success,
      ),
      _SummaryMetricCard(
        label: 'Ausentes', //despues de 3 minutos hasta que termina la hora
        value: '${vm.overview.idleCount}',
        subtitle: 'Sesión abierta sin actividad',
        dotColor: appColors.warning,
      ),
      _SummaryMetricCard(
        label: 'Conexiones del periodo',
        value: '${vm.overview.sessionHistory.length}',
        subtitle: 'Filtro: ${vm.periodPreset.label}',
        dotColor: theme.colorScheme.primary,
      ),
      _SummaryMetricCard(
        label: 'Mayor uso del periodo',
        value: topUser != null ? topUser.effectiveName : 'Sin registros',
        subtitle: topUser != null
            ? '${_formatDuration(topUser.totalUsageMinutes)} · ${topUser.totalSessions} conex.'
            : '0 conexiones en el rango',
        dotColor: theme.colorScheme.primary,
        compactValue: true,
      ),
    ];

    if (maxWidth >= 840) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    final cols = maxWidth < 340 ? 1 : 2;
    final spacing = 8.0;
    final cardWidth = (maxWidth - (spacing * (cols - 1))) / cols;

    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [for (final c in cards) SizedBox(width: cardWidth, child: c)],
    );
  }

  Widget _buildActiveSessionsTab(
    BuildContext context,
    SessionControlViewModel vm, {
    required double horizontalPad,
  }) {
    final sessions = vm.filteredActiveSessions;
    final theme = Theme.of(context);
    final appColors = context.appColors;

    if (sessions.isEmpty) {
      return _buildEmptyState(
        context,
        icon: Icons.devices_outlined,
        title: vm.searchQuery.isEmpty
            ? 'No hay sesiones activas en este momento'
            : 'Ninguna sesión activa coincide con "${vm.searchQuery}"',
        subtitle:
            'Las sesiones sin actividad durante más de 60 minutos se cierran automáticamente.',
      );
    }

    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 14),
      itemCount: sessions.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final s = sessions[index];
        final isOnline = s.presence == SessionPresence.online;
        final isClosing = vm.isClosingSession(s.sessionId);

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: AppRadius.allMd,
            border: Border.all(color: appColors.neutralBorder),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 220, maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _PresenceDot(
                          color: isOnline
                              ? appColors.success
                              : appColors.warning,
                        ),
                        Text(
                          s.effectiveName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '@${s.username}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        AppBadge(
                          label: s.presence.label,
                          tone: isOnline
                              ? AppBadgeTone.success
                              : AppBadgeTone.warning,
                          compact: true,
                        ),
                        AppBadge(
                          label: s.roleName ?? s.roleCode,
                          tone: AppBadgeTone.neutral,
                          compact: true,
                        ),
                        if (s.isCurrentSession)
                          const AppBadge(
                            label: 'Tu sesión actual',
                            tone: AppBadgeTone.primary,
                            compact: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        _MetaItem(
                          icon: Icons.devices_outlined,
                          text: s.deviceSummary,
                        ),
                        if (s.ipAddress != null &&
                            s.ipAddress!.trim().isNotEmpty)
                          _MetaItem(
                            icon: Icons.lan_outlined,
                            text: 'IP: ${s.ipAddress}',
                          ),
                        _MetaItem(
                          icon: Icons.login_outlined,
                          text: 'Ingreso: ${_fmtDateTime(s.createdAt)}',
                        ),
                        _MetaItem(
                          icon: Icons.schedule_outlined,
                          text:
                              'Últ. actividad: ${_formatIdleAgo(s.idleSeconds)} · ${_formatDuration(s.durationMinutes)} conectado',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!s.isCurrentSession)
                OutlinedButton.icon(
                  key: ValueKey('force_close_session_${s.sessionId}'),
                  onPressed: isClosing ? null : () => _confirmForceClose(vm, s),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: appColors.danger,
                    side: BorderSide(
                      color: appColors.danger.withValues(alpha: 0.45),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: isClosing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.logout, size: 16),
                  label: const Text('Cerrar sesión'),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUsageRankingTab(
    BuildContext context,
    SessionControlViewModel vm, {
    required double horizontalPad,
  }) {
    final ranking = vm.filteredUsageRanking;
    final theme = Theme.of(context);
    final appColors = context.appColors;

    if (ranking.isEmpty) {
      return _buildEmptyState(
        context,
        icon: Icons.bar_chart_outlined,
        title: 'No se encontraron usuarios',
        subtitle: 'Ajusta el texto de búsqueda o el rango de fechas.',
      );
    }

    final maxMinutes = ranking.fold<int>(
      1,
      (prev, el) => math.max(prev, el.totalUsageMinutes),
    );

    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 14),
      itemCount: ranking.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final u = ranking[index];
        final ratio = (u.totalUsageMinutes / maxMinutes).clamp(0.0, 1.0);
        final presenceTone = switch (u.presence) {
          SessionPresence.online => AppBadgeTone.success,
          SessionPresence.idle => AppBadgeTone.warning,
          _ => AppBadgeTone.neutral,
        };

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: AppRadius.allMd,
            border: Border.all(color: appColors.neutralBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: index == 0 && u.totalSessions > 0
                              ? theme.colorScheme.primary.withValues(
                                  alpha: 0.12,
                                )
                              : appColors.neutralSurface,
                          borderRadius: AppRadius.allSm,
                          border: Border.all(color: appColors.neutralBorder),
                        ),
                        child: Text(
                          '#${index + 1}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: index == 0 && u.totalSessions > 0
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              u.effectiveName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '@${u.username} · ${u.roleName ?? u.roleCode}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppBadge(
                        label: u.presence.label,
                        tone: presenceTone,
                        compact: true,
                      ),
                      AppBadge(
                        label: '${u.totalSessions} conex.',
                        tone: AppBadgeTone.neutral,
                        compact: true,
                      ),
                      AppBadge(
                        label: _formatDuration(u.totalUsageMinutes),
                        tone: u.totalUsageMinutes > 0
                            ? AppBadgeTone.primary
                            : AppBadgeTone.neutral,
                        compact: true,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: AppRadius.allSm,
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 5,
                  backgroundColor: appColors.neutralSurface,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    theme.colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                u.lastConnectedAt != null
                    ? 'Última conexión: ${_fmtDateTime(u.lastConnectedAt!)}${u.lastActivityAt != null ? " · Última actividad: ${_fmtDateTime(u.lastActivityAt!)}" : ""}'
                    : 'Sin inicios de sesión registrados aún',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHistoryTab(
    BuildContext context,
    SessionControlViewModel vm, {
    required double horizontalPad,
  }) {
    final history = vm.filteredSessionHistory;
    final theme = Theme.of(context);
    final appColors = context.appColors;

    return ListView(
      padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: 10),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final filter in SessionHistoryFilter.values)
              ChoiceChip(
                label: Text(filter.label),
                selected: vm.historyFilter == filter,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => vm.setHistoryFilter(filter),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (history.isEmpty)
          _buildEmptyState(
            context,
            icon: Icons.history_outlined,
            title: 'No hay registros de sesiones en este filtro',
            subtitle:
                'Prueba ampliar el periodo (7 días, Este mes o Todo) o limpiar el buscador.',
          )
        else
          for (var index = 0; index < history.length; index++) ...[
            if (index > 0) const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final s = history[index];
                final badgeTone = switch (s.presence) {
                  SessionPresence.online => AppBadgeTone.success,
                  SessionPresence.idle => AppBadgeTone.warning,
                  _ => AppBadgeTone.neutral,
                };
                final endTime = s.closedAt ?? s.lastActivityAt;

                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: AppRadius.allMd,
                    border: Border.all(color: appColors.neutralBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            s.effectiveName,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '@${s.username}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          AppBadge(
                            label: s.isActive
                                ? s.presence.label
                                : s.closeReasonLabel,
                            tone: badgeTone,
                            compact: true,
                          ),
                          AppBadge(
                            label: _formatDuration(s.durationMinutes),
                            tone: AppBadgeTone.neutral,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          _MetaItem(
                            icon: Icons.login_outlined,
                            text: 'Inicio: ${_fmtDateTime(s.createdAt)}',
                          ),
                          _MetaItem(
                            icon: s.isActive
                                ? Icons.access_time
                                : Icons.logout_outlined,
                            text: s.isActive
                                ? 'Últ. actividad: ${_fmtDateTime(s.lastActivityAt)}'
                                : 'Fin: ${_fmtDateTime(endTime)}',
                          ),
                          _MetaItem(
                            icon: Icons.devices_outlined,
                            text: s.deviceSummary,
                          ),
                          if (s.ipAddress != null &&
                              s.ipAddress!.trim().isNotEmpty)
                            _MetaItem(
                              icon: Icons.lan_outlined,
                              text: 'IP: ${s.ipAddress}',
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _fmtDay(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

  static String _fmtDateTime(DateTime dt) {
    final d = _fmtDay(dt);
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    final suffix = dt.hour < 12 ? 'a. m.' : 'p. m.';
    return '$d $h12:$mm $suffix';
  }

  static String _formatDuration(int minutes) {
    if (minutes <= 0) return '0 min';
    if (minutes < 60) return '$minutes min';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '$h h' : '$h h $m min';
  }

  static String _formatIdleAgo(int seconds) {
    if (seconds < 60) return 'hace ${math.max(0, seconds)} s';
    final mins = seconds ~/ 60;
    if (mins < 60) return 'hace $mins min';
    return 'hace ${mins ~/ 60} h';
  }
}

class _SummaryMetricCard extends StatelessWidget {
  const _SummaryMetricCard({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.dotColor,
    this.compactValue = false,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color dotColor;
  final bool compactValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appColors = context.appColors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: appColors.neutralSurface,
        borderRadius: AppRadius.allMd,
        border: Border.all(color: appColors.neutralBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _PresenceDot(color: dotColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                (compactValue
                        ? theme.textTheme.titleSmall
                        : theme.textTheme.titleMedium)
                    ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PresenceDot extends StatelessWidget {
  const _PresenceDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _MetaItem extends StatelessWidget {
  const _MetaItem({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
