part of 'document_settings.dart';

/// One row interaction shell for Pixel layers and fixed world planes.
/// The renderer owns the thumbnail, native settings and available operations.
Widget _layerTile(
  BuildContext context, {
  required bool floating,
  required bool active,
  required bool selected,
  bool indented = false,
  required VoidCallback? onTap,
  required List<Widget> children,
}) {
  final phone = floating && MediaQuery.sizeOf(context).shortestSide < 600;
  final scheme = Theme.of(context).colorScheme;
  final marker = floating ? AppAccents.layerActive : scheme.primary;
  const dropColor = AppAccents.moveBlue;
  return Padding(
    padding: EdgeInsets.fromLTRB(indented ? 16 : 6, 2, 6, 2),
    child: Material(
      color: selected
          ? (floating ? AppAccents.layerSelection : scheme.secondaryContainer)
          : (floating ? Colors.transparent : Colors.transparent),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(
          width: phone
              ? 1
              : active || selected
              ? 2
              : 1,
          color: active
              ? marker
              : selected
              ? dropColor
              : phone
              ? Colors.transparent
              : const Color(0xff414349),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(children: children),
      ),
    ),
  );
}

Widget _layerEye({
  required int index,
  required bool visible,
  required ValueChanged<bool> change,
  required Color text,
  required Color secondary,
}) => IconButton(
  tooltip: '${visible ? 'Hide' : 'Show'} layer ${index + 1}',
  onPressed: () => change(!visible),
  visualDensity: VisualDensity.compact,
  constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
  padding: EdgeInsets.zero,
  icon: IconTheme.merge(
    data: IconThemeData(size: 19, color: visible ? text : secondary),
    child: TipIcon(
      visible ? Icons.visibility_outlined : Icons.visibility_off_outlined,
    ),
  ),
);

Widget _layerOpacity({
  required String label,
  required double opacity,
  required VoidCallback cancel,
  required ValueChanged<double> start,
  required ValueChanged<double> change,
  required ValueChanged<double> finish,
}) => Semantics(
  label: label,
  child: Listener(
    onPointerCancel: (_) => cancel(),
    child: FineSlider(
      value: opacity,
      activeColor: AppAccents.layerActive,
      inactiveColor: const Color(0xff49484e),
      onChangeStart: start,
      onChanged: change,
      onChangeEnd: finish,
    ),
  ),
);

/// Simple stack adapter. Only the renderer supplies thumbnails and state.
/// Fixed planes never expose destructive or unsupported stack operations.
class PlaneLayerRow extends StatefulWidget {
  const PlaneLayerRow({
    super.key,
    required this.index,
    required this.active,
    required this.name,
    required this.kind,
    required this.thumbnail,
    required this.visible,
    required this.opacity,
    required this.select,
    required this.rename,
    required this.visibility,
    required this.preview,
    required this.commit,
  });
  final int index;
  final bool active, visible;
  final String name, kind;
  final Widget thumbnail;
  final double opacity;
  final VoidCallback select;
  final ValueChanged<String> rename;
  final ValueChanged<bool> visibility;
  final ValueChanged<double> preview, commit;
  @override
  State<PlaneLayerRow> createState() => _PlaneLayerRowState();
}

class _PlaneLayerRowState extends State<PlaneLayerRow> {
  bool editing = false;
  double? draft;
  @override
  Widget build(BuildContext context) {
    const text = Color(0xfff5f2ee), secondary = Color(0xffbdbbc1);
    final value = draft ?? widget.opacity;
    return Column(
      children: [
        _layerTile(
          context,
          floating: true,
          active: widget.active,
          selected: widget.active,
          onTap: widget.select,
          children: [
            Padding(
              padding: const EdgeInsets.all(6),
              child: SizedBox.square(dimension: 48, child: widget.thumbnail),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (editing)
                    _InlineLayerName(
                      name: widget.name,
                      color: text,
                      onCommit: (name) {
                        if (!mounted) return;
                        setState(() => editing = false);
                        if (name != widget.name) widget.rename(name);
                      },
                    )
                  else
                    Text(
                      widget.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  Text(
                    '${widget.kind} · ${(value * 100).round()}%',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: secondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            _layerEye(
              index: widget.index,
              visible: widget.visible,
              change: widget.visibility,
              text: text,
              secondary: secondary,
            ),
            IconButton(
              tooltip: 'Rename ${widget.name}',
              icon: const TipIcon(Icons.edit_outlined, size: 18),
              onPressed: () => setState(() => editing = true),
            ),
          ],
        ),
        if (widget.active)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _OpacityLabel(
                  value,
                  const TextStyle(fontSize: 12, color: secondary),
                  prefix: 'Opacity ',
                ),
                Expanded(
                  child: _layerOpacity(
                    label: 'Opacity for ${widget.name}',
                    opacity: value,
                    cancel: () {
                      setState(() => draft = null);
                      widget.preview(widget.opacity);
                    },
                    start: (_) {},
                    change: (v) {
                      setState(() => draft = v);
                      widget.preview(v);
                    },
                    finish: (v) {
                      setState(() => draft = null);
                      widget.commit(v);
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
