import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../application/app_settings.dart';
import '../../search/byok/api_key_store.dart';
import '../../search/byok/byok_provider.dart';
import '../strings_ar.dart';

/// BYOK settings (spec §8 "واجهة الإعدادات").
///
/// BYOK is future architecture in this release: no provider has passed the
/// review in [ByokReview], so the section only states that the feature is not
/// available and why. No key field, save, enable or test control is rendered
/// for a provider unless its review is approved; passing an unapproved
/// provider in [providers] still renders nothing for it.
class ByokSection extends StatelessWidget {
  const ByokSection({
    super.key,
    this.providers = ByokRegistry.eligible,
    this.deferred = ByokRegistry.deferred,
    this.locked = false,
  });

  final List<ByokProvider> providers;
  final List<DeferredByokProvider> deferred;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final approved = ByokRegistry.approvedOnly(providers);
    return Column(
      key: const Key('byokSection'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Text(S.byokTitle,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold)),
          ),
          if (approved.isEmpty)
            Chip(
              key: const Key('byokUnavailableChip'),
              visualDensity: VisualDensity.compact,
              label: const Text(S.byokUnavailable),
              backgroundColor: cs.surfaceContainerHighest,
            ),
        ]),
        const SizedBox(height: 6),
        if (approved.isEmpty) ...[
          Text(S.byokNoneEligible,
              key: const Key('byokUnavailableText'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant, height: 1.5)),
          const SizedBox(height: 4),
          Text(S.byokWikipediaNoKey,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant, height: 1.5)),
        ],
        for (final p in approved)
          ByokProviderTile(provider: p, locked: locked),
        for (final d in deferred)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.block, size: 18),
            title: Text('${d.nameAr} — ${S.byokDeferred}'),
            subtitle: Text(d.reasonAr, style: theme.textTheme.bodySmall),
          ),
      ],
    );
  }
}

class ByokProviderTile extends StatefulWidget {
  const ByokProviderTile(
      {super.key, required this.provider, this.locked = false});
  final ByokProvider provider;
  final bool locked;
  @override
  State<ByokProviderTile> createState() => _ByokProviderTileState();
}

class _ByokProviderTileState extends State<ByokProviderTile> {
  final _field = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _tail;
  bool _enabled = false;
  String? _error;

  ByokProvider get p => widget.provider;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _field.clear();
    _field.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final store = context.read<ApiKeyStore>();
    final settings = context.read<AppSettings>();
    final tail = await store.last4(p.id);
    final enabled = tail != null && await settings.isByokProviderEnabled(p.id);
    if (mounted) {
      setState(() {
        _tail = tail;
        _enabled = enabled;
      });
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _save() async {
    final err = ApiKeyRules.validate(_field.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<ApiKeyStore>().save(p.id, _field.text);
      _field.clear(); // never shown again after saving
      _snack(S.byokSaved);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _delete() async {
    final store = context.read<ApiKeyStore>();
    final settings = context.read<AppSettings>();
    setState(() => _busy = true);
    try {
      await store.delete(p.id);
      await settings.setByokProviderEnabled(p.id, false);
      _snack(S.byokDeleted);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _test() async {
    final test = p.testConnection;
    if (test == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(S.byokTestConfirmTitle),
        content: const Text(S.byokTestConfirmBody),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text(S.cancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(S.byokTest)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final store = context.read<ApiKeyStore>();
    setState(() => _busy = true);
    var passed = false;
    try {
      final key = await store.readForRequest(p.id);
      if (key != null) passed = await test(key);
    } catch (_) {
      passed = false; // never surface exception text: it may echo headers
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    _snack(passed ? S.byokTestOk : S.byokTestFailed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final disabled = _busy || widget.locked;
    return Padding(
      key: Key('byok-${p.id}'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(p.nameAr,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text(S.byokEnable),
            value: _enabled,
            onChanged: (disabled || _tail == null)
                ? null
                : (v) async {
                    await context
                        .read<AppSettings>()
                        .setByokProviderEnabled(p.id, v);
                    await _refresh();
                  },
          ),
          if (_tail != null)
            Text('${S.byokSavedTail} ••••$_tail',
                style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          TextField(
            key: Key('byok-field-${p.id}'),
            controller: _field,
            obscureText: _obscure,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            enabled: !disabled,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              isDense: true,
              hintText: S.byokKeyHint,
              errorText: _error,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            FilledButton.tonal(
                onPressed: disabled ? null : _save,
                child: const Text(S.byokSave)),
            if (_tail != null)
              OutlinedButton(
                  onPressed: disabled ? null : _delete,
                  child: const Text(S.byokDelete)),
            if (_tail != null && p.testConnection != null)
              OutlinedButton(
                  onPressed: disabled ? null : _test,
                  child: const Text(S.byokTest)),
          ]),
          const SizedBox(height: 6),
          Text(p.costNoteAr, style: theme.textTheme.bodySmall),
          Text(p.dataSentNoteAr, style: theme.textTheme.bodySmall),
          SelectableText('${S.byokTerms}: ${p.termsUrl}',
              style: theme.textTheme.bodySmall?.copyWith(color: cs.primary)),
          const SizedBox(height: 4),
          Text(S.byokLocalWarning,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant, fontSize: 11)),
        ],
      ),
    );
  }
}
