import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../features/api_client/domain/models/variable_extraction.dart';
import '../../features/api_client/domain/services/variable_resolver.dart';
import '../../features/collections/presentation/collection_providers.dart';
import '../../features/environments/presentation/environment_providers.dart';
import '../../features/workspace/presentation/variable_updater.dart';
import 'dialogs.dart';

/// Shows a small card at [anchor] (global position) with the value of
/// `{{name}}` and where it comes from, and lets the user change it.
Future<void> showVariablePopover(
  BuildContext context, {
  required String name,
  required String? collectionId,
  required Offset anchor,
}) => showDialog<void>(
  context: context,
  barrierColor: Colors.transparent,
  builder: (_) => CustomSingleChildLayout(
    delegate: _PopoverLayout(anchor),
    child: _VariablePopover(name: name, collectionId: collectionId),
  ),
);

/// Places the card below [anchor], kept inside the window.
class _PopoverLayout extends SingleChildLayoutDelegate {
  _PopoverLayout(this.anchor);
  final Offset anchor;

  static const _margin = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(constraints.biggest).deflate(
        const EdgeInsets.all(_margin),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final maxX = math.max(_margin, size.width - child.width - _margin);
    final maxY = math.max(_margin, size.height - child.height - _margin);
    var y = anchor.dy + 14;
    if (y + child.height > size.height - _margin) {
      y = anchor.dy - child.height - 14;
    }
    return Offset(
      (anchor.dx - 24).clamp(_margin, maxX).toDouble(),
      y.clamp(_margin, maxY).toDouble(),
    );
  }

  @override
  bool shouldRelayout(_PopoverLayout old) => old.anchor != anchor;
}

class _VariablePopover extends ConsumerStatefulWidget {
  const _VariablePopover({required this.name, required this.collectionId});

  final String name;
  final String? collectionId;

  @override
  ConsumerState<_VariablePopover> createState() => _VariablePopoverState();
}

class _VariablePopoverState extends ConsumerState<_VariablePopover> {
  late final VariableValue? _initial = ref
      .read(requestResolverProvider(widget.collectionId))
      .lookup(widget.name);
  late final _value = TextEditingController(text: _initial?.value ?? '');
  late bool _obscure = _initial?.isSecret ?? false;
  ExtractionTarget? _target;
  bool _saving = false;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _save(ExtractionTarget target) async {
    setState(() => _saving = true);
    final note = await guarded(
      context,
      () => setVariables(ref.read, target, widget.collectionId, {
        widget.name: _value.text,
      }),
    );
    if (!mounted) return;
    if (note != null && note.ok) {
      Navigator.pop(context);
      return;
    }
    if (note != null) showToast(context, note.message, error: true);
    setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = ref.watch(activeEnvironmentProvider);
    final globals = ref.watch(globalsEnvironmentProvider);
    final initial = _initial;
    final isDynamic = initial?.source == VariableSource.dynamic;

    bool enabled(ExtractionTarget t) => switch (t) {
      ExtractionTarget.environment => active != null,
      ExtractionTarget.collection => widget.collectionId != null,
      ExtractionTarget.globals => globals != null,
    };
    String label(ExtractionTarget t) => switch (t) {
      ExtractionTarget.environment =>
        active == null ? 'Environment (none selected)' : 'Env: ${active.name}',
      ExtractionTarget.collection =>
        widget.collectionId == null
            ? 'Collection (request not saved)'
            : 'Collection',
      ExtractionTarget.globals => 'Globals',
    };
    // Defaults to the scope the value currently comes from.
    final source = switch (initial?.source) {
      VariableSource.environment => ExtractionTarget.environment,
      VariableSource.collection => ExtractionTarget.collection,
      VariableSource.global => ExtractionTarget.globals,
      _ => null,
    };
    final target =
        _target ??
        source ??
        ExtractionTarget.values.where(enabled).firstOrNull ??
        ExtractionTarget.environment;
    final canSave = !_saving && !isDynamic && enabled(target);

    final mono = AppTheme.mono(context, size: 12.5);
    return Material(
      elevation: 8,
      color: colors.panelRaised,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 340,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '{{${widget.name}}}',
                    overflow: TextOverflow.ellipsis,
                    style: mono.copyWith(
                      color: initial == null
                          ? colors.variableUnresolved
                          : colors.variable,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  initial == null
                      ? 'Not defined'
                      : isDynamic
                      ? 'Dynamic'
                      : label(source!),
                  style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (isDynamic)
              Text(
                VariableResolver.dynamicVariables[widget.name] ??
                    'Generated on every use.',
                style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
              )
            else ...[
              TextField(
                key: const ValueKey('variable-popover-value'),
                controller: _value,
                autofocus: true,
                obscureText: _obscure,
                style: mono,
                minLines: 1,
                maxLines: _obscure ? 1 : 4,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Value',
                  suffixIcon: (initial?.isSecret ?? false)
                      ? IconButton(
                          iconSize: 16,
                          tooltip: _obscure ? 'Show' : 'Hide',
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        )
                      : null,
                ),
                onSubmitted: (_) => canSave ? _save(target) : null,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<ExtractionTarget>(
                key: const ValueKey('variable-popover-target'),
                initialValue: target,
                isDense: true,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Save to'),
                items: [
                  for (final t in ExtractionTarget.values)
                    DropdownMenuItem(
                      value: t,
                      enabled: enabled(t),
                      child: Text(
                        label(t),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: enabled(t) ? null : colors.textMuted,
                        ),
                      ),
                    ),
                ],
                onChanged: (t) => setState(() => _target = t),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    key: const ValueKey('variable-popover-save'),
                    onPressed: canSave ? () => _save(target) : null,
                    child: Text(initial == null ? 'Create' : 'Save'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
