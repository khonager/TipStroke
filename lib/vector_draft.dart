part of 'vector_editor.dart';

Future<String> readSvgBytes(Stream<List<int>> stream) async {
  final bytes = BytesBuilder(copy: false);
  await for (final part in stream) {
    if (bytes.length + part.length > VectorSource.maxLength) {
      throw const FormatException('Choose an SVG up to 4 MB.');
    }
    bytes.add(part);
  }
  return utf8.decode(bytes.takeBytes());
}

Future<({String name, String svg})?> pickSvgFile() async {
  final file = await FilePicker.pickFile(type: FileType.any);
  if (file == null) return null;
  return (name: file.name, svg: await readSvgBytes(file.readAsByteStream()));
}

/// A temporary, single-frame edit just like the text dialog. It owns no store
/// and never saves an intermediate state. Applying returns a single command
/// to the drawing history, while backing out discards every draft change.
Future<VectorSource?> editLayerPaths(
  BuildContext context,
  VectorSource source,
) => Navigator.of(context).push<VectorSource>(
  MaterialPageRoute(
    builder: (context) => VectorTools._draft(
      source,
      (tools) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Cancel path editing',
            onPressed: () => Navigator.pop(context),
            icon: const TipIcon(Icons.close),
          ),
          actions: [
            tools.button('Undo', Icons.undo, tools.undoAction),
            tools.button('Redo', Icons.redo, tools.redoAction),
            tools.colorButton(),
            TextButton(
              onPressed: tools.idle && tools.undo.isNotEmpty
                  ? () {
                      try {
                        final result = VectorSource.fromFrame(tools.frame);
                        Navigator.pop(context, result);
                      } on FormatException catch (e) {
                        tools.report(e);
                      }
                    }
                  : null,
              child: const Text('Apply paths'),
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (_, box) {
              final wide = box.maxWidth >= 700 && box.maxHeight < 500;
              return Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                children: [
                  Expanded(child: _PathSurface(tools)),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: wide ? 308 : 520,
                      maxHeight: wide ? box.maxHeight : box.maxHeight * .43,
                    ),
                    child: SingleChildScrollView(child: tools.dock()),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  ),
);

class _PathSurface extends StatefulWidget {
  const _PathSurface(this.tools);
  final VectorToolsState tools;
  @override
  State<_PathSurface> createState() => _PathSurfaceState();
}

class _PathSurfaceState extends State<_PathSurface> {
  final camera = TransformationController();
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tools = widget.tools;
    return LayoutBuilder(
      builder: (_, bounds) {
        final size = tools.frame.size;
        final scale =
            .95 *
            math.min(
              bounds.maxWidth / size.width,
              bounds.maxHeight / size.height,
            );
        if (scale <= 0) return const SizedBox.shrink();
        return InteractiveViewer(
          transformationController: camera,
          panEnabled: tools.pan,
          scaleEnabled: tools.pan,
          maxScale: 32,
          child: Center(
            child: Listener(
              key: const ValueKey('svg-path-surface'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => tools.down(
                e.pointer,
                e.localPosition / scale,
                scale * camera.value.getMaxScaleOnAxis(),
              ),
              onPointerMove: (e) =>
                  tools.drag(e.pointer, e.localPosition / scale),
              onPointerUp: (e) => tools.end(e.pointer, e.localPosition / scale),
              onPointerCancel: (e) =>
                  tools.end(e.pointer, Offset.zero, cancel: true),
              child: CustomPaint(
                size: size * scale,
                painter: tools.painter(Offset.zero, scale, 0),
              ),
            ),
          ),
        );
      },
    );
  }
}
