import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'adaptive_repository.dart';

class AdaptiveTile extends StatelessWidget {
  const AdaptiveTile({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'profile-adaptive',
    child: ListTile(
      leading: const Icon(Icons.insights),
      title: Text(S.of(context).adaptiveTitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const AdaptiveScreen()),
      ),
    ),
  );
}

class CompleteFoodDay extends StatefulWidget {
  final DateTime day;
  const CompleteFoodDay({super.key, required this.day});
  @override
  State<CompleteFoodDay> createState() => _CompleteFoodDayState();
}

class _CompleteFoodDayState extends State<CompleteFoodDay> {
  @override
  Widget build(BuildContext context) {
    if (!locator.isRegistered<AdaptiveRepository>()) {
      return const SizedBox.shrink();
    }
    final repo = locator<AdaptiveRepository>();
    return ListenableBuilder(
      listenable: repo,
      builder: (c, _) => FutureBuilder<bool>(
        future: repo.isComplete(widget.day),
        builder: (c, s) => Semantics(
          identifier: 'diary-complete-food',
          child: SwitchListTile(
            title: Text(S.of(context).adaptiveComplete),
            value: s.data ?? false,
            onChanged: (v) async {
              try {
                await repo.confirm(widget.day, v);
                if (mounted) setState(() {});
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(S.of(context).adaptiveInsufficient)),
                  );
                }
              }
            },
          ),
        ),
      ),
    );
  }
}

class AdaptiveScreen extends StatefulWidget {
  const AdaptiveScreen({super.key});
  @override
  State<AdaptiveScreen> createState() => _AdaptiveScreenState();
}

class _AdaptiveScreenState extends State<AdaptiveScreen> {
  late final repo = locator<AdaptiveRepository>();
  AdaptiveReview? review;
  UserEntity? user;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    repo.db.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    repo.db.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final profile = repo.db.activeProfileId;
    if (mounted) {
      setState(() {
        loading = true;
        review = null;
        user = null;
      });
    }
    try {
      final u = await locator<GetUserUsecase>().getUserData();
      final r = await repo.review(u);
      if (mounted && profile == repo.db.activeProfileId) {
        setState(() {
          user = u;
          review = r;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  void _refreshHome() {
    if (locator.isRegistered<DiaryBloc>()) {
      locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    }
    if (locator.isRegistered<CalendarDayBloc>()) {
      locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
    }
    if (locator.isRegistered<HomeBloc>()) {
      locator<HomeBloc>().add(const LoadItemsEvent());
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final r = review;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.adaptiveTitle),
        actions: [
          Semantics(
            identifier: 'adaptive-refresh',
            child: IconButton(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(s.adaptiveExplain),
          const SizedBox(height: 24),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (r == null)
            Text(s.adaptiveInsufficient)
          else ...[
            Text(s.adaptiveEstimate),
            Text(
              '${r.estimate.maintenance.round()} ± ${r.estimate.uncertainty95.round()}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            Text(s.adaptiveReview),
            Text(
              '${r.current.round()} → ${r.target.round()}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            if (!repo.reviewDue) Text(s.adaptiveWaiting),
            Semantics(
              identifier: 'adaptive-apply',
              child: FilledButton(
                onPressed: repo.reviewDue
                    ? () async {
                        final ok = await repo.apply(r, user!);
                        if (!context.mounted) return;
                        if (!ok) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(s.adaptiveChanged)),
                          );
                        }
                        _refreshHome();
                        await _load();
                      }
                    : null,
                child: Text(s.adaptiveApply),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Semantics(
            identifier: 'adaptive-formula',
            child: OutlinedButton(
              onPressed: () async {
                await repo.useFormula();
                _refreshHome();
                await _load();
              },
              child: Text(s.adaptiveFormula),
            ),
          ),
        ],
      ),
    );
  }
}
