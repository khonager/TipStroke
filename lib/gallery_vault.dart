import 'background_export.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'dart:async';
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/services.dart';
import 'display_rotation.dart';
import 'gallery_store.dart';
import 'vault_passcode.dart';
import 'vault_passcode_prompt.dart';
import 'gallery_masonry.dart';
import 'gallery_inspection.dart';

Future<bool> authenticateVault(BuildContext context, GalleryStore store) async {
  final code = VaultPasscode(store.root);
  if (await code.enabled) {
    return context.mounted && await promptVaultPasscode(context, code);
  }
  if (defaultTargetPlatform == TargetPlatform.linux) {
    return context.mounted && await promptVaultPasscode(context, code, configure: true);
  }
  return authenticateDevice();
}

Future<bool> authenticateDevice() async =>
    await const MethodChannel(
      'dev.tipstroke/media',
    ).invokeMethod<bool>('authenticateVault') ??
    false;

/// Above the app navigator so editor dialogs are covered when a private
/// session returns from the background. Keep the editor mounted while locked.
class VaultShield extends StatefulWidget {
  const VaultShield({super.key, required this.child});
  final Widget child;
  static VaultShieldState? of(BuildContext context) =>
      context.findAncestorStateOfType<VaultShieldState>();
  @override
  State<VaultShield> createState() => VaultShieldState();
}

class VaultShieldState extends State<VaultShield> with WidgetsBindingObserver {
  bool active = false, locked = false, prompting = false;
  String? error;
  int session = 0;
  VaultPasscode? code;
  Completer<bool>? pinPrompt;

  void closePin(bool success) {
    final prompt = pinPrompt;
    if (prompt == null) return;
    pinPrompt = null;
    prompt.complete(success);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    closePin(false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (pinPrompt != null &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      closePin(false);
    }
    if (active && state != AppLifecycleState.resumed && !locked) {
      setState(() => locked = true);
    } else if (active && state == AppLifecycleState.resumed) {
      setState(() {});
    }
  }

  bool get backgrounded {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
  }

  Future<void> begin(GalleryStore store) async {
    if (defaultTargetPlatform != TargetPlatform.linux) {
      await const MethodChannel('dev.tipstroke/media').invokeMethod<void>('setVaultActive', true);
    }
    if (!mounted) return;
    session++;
    setState(() {
      code = VaultPasscode(store.root);
      active = true;
      locked = backgrounded;
      error = null;
    });
  }

  Future<void> finish() async {
    BackgroundExport.cancelPrivate();
    try {
      if (defaultTargetPlatform != TargetPlatform.linux) {
        await const MethodChannel('dev.tipstroke/media').invokeMethod<void>('setVaultActive', false);
      }
    } finally {
      if (mounted) {
        session++;
        setState(() {
          closePin(false);
          code = null;
          active = locked = prompting = false;
          error = null;
        });
      }
    }
  }

  Future<void> unlock() async {
    if (prompting) return;
    final id = session;
    setState(() {
      prompting = true;
      error = null;
    });
    try {
      final usePin = await code!.enabled;
      if (!mounted || id != session || backgrounded) return;
      final bool success;
      if (usePin) {
        final response = Completer<bool>();
        setState(() => pinPrompt = response);
        success = await response.future;
      } else {
        success = await authenticateDevice();
      }
      if (mounted && id == session && success && !backgrounded)
        setState(() => locked = false);
    } on PlatformException catch (e) {
      if (mounted && id == session)
        setState(() => error = e.message ?? 'Could not unlock.');
    } finally {
      if (mounted && id == session) setState(() => prompting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = WidgetsBinding.instance.lifecycleState;
    final covered =
        active &&
        (locked || (state != null && state != AppLifecycleState.resumed));
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: covered,
          child: ExcludeFocus(excluding: covered, child: widget.child),
        ),
        if (covered)
          Material(
            child: SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      onPressed: prompting ? null : unlock,
                      icon: const TipIcon(Icons.lock_outline),
                      label: const Text('Unlock vault'),
                    ),
                    if (error != null) Text(error!),
                  ],
                ),
              ),
            ),
          ),
        if (covered && pinPrompt != null)
          HeroControllerScope.none(
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Material(
                  child: Center(
                    child: VaultPasscodeDialog(code!, false, onClose: closePin),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Recognize a downward pull followed by a stationary hold without claiming
/// the gallery's scroll, tap, pinch or card reorder gestures.
class VaultPull extends StatefulWidget {
  const VaultPull({
    super.key,
    required this.enabled,
    required this.open,
    required this.child,
  });
  final bool enabled;
  final VoidCallback open;
  final Widget child;
  @override
  State<VaultPull> createState() => _VaultPullState();
}

class _VaultPullState extends State<VaultPull> {
  Timer? timer;
  int? pointer;
  Offset start = Offset.zero, anchor = Offset.zero;
  void clear() {
    timer?.cancel();
    timer = null;
    pointer = null;
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (e) {
      if (pointer != null || !widget.enabled || e.localPosition.dy > 96) {
        clear();
        return;
      }
      pointer = e.pointer;
      start = anchor = e.position;
    },
    onPointerMove: (e) {
      if (e.pointer != pointer) return;
      final delta = e.position - start;
      if (delta.dx.abs() > 40 || delta.dy < -8) {
        clear();
        return;
      }
      if (delta.dy < 64) {
        timer?.cancel();
        timer = null;
        return;
      }
      if (timer != null && (e.position - anchor).distance < 10) return;
      anchor = e.position;
      timer?.cancel();
      timer = Timer(const Duration(milliseconds: 650), () {
        clear();
        if (mounted && widget.enabled) widget.open();
      });
    },
    onPointerUp: (e) {
      if (pointer == e.pointer) clear();
    },
    onPointerCancel: (_) => clear(),
    child: widget.child,
  );
}

class PrivateDrawings extends StatefulWidget {
  const PrivateDrawings({
    super.key,
    required this.store,
    required this.editor,
    required this.cardWidth,
    this.previewSize,
  });
  final int cardWidth;
  final double? previewSize;
  final GalleryStore store;
  final Widget Function(GalleryProject) editor;
  @override
  State<PrivateDrawings> createState() => _PrivateDrawingsState();
}

class _PrivateDrawingsState extends State<PrivateDrawings> {
  late Future<List<GalleryProject>> items = widget.store.listVault();
  bool busy = false;
  void refresh() {
    final updated = widget.store.listVault();
    setState(() {
      items = updated;
    });
  }

  final inspection = InspectionCache();

  Future<void> open(GalleryProject project) async {
    await Navigator.push<void>(
      context,
      DrawingRoute(builder: (_) => widget.editor(project)),
    );
    await galleryThumbnail(project).evict();
    if (mounted) refresh();
  }

  Future<void> restore(GalleryProject p) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.store.moveVault(p, intoVault: false);
      if (mounted) refresh();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not return drawing to gallery. $e')),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Vault'),
      actions: [
        IconButton(
          tooltip: 'Vault passcode',
          icon: const TipIcon(Icons.password),
          onPressed: busy
              ? null
              : () => promptVaultPasscode(
                  context,
                  VaultPasscode(widget.store.root),
                  configure: true,
                ),
        ),
      ],
    ),
    body: FutureBuilder<List<GalleryProject>>(
      future: items,
      builder: (_, state) {
        if (state.hasError)
          return Center(
            child: TextButton(
              onPressed: refresh,
              child: const Text('Retry loading drawings'),
            ),
          );
        if (!state.hasData)
          return const Center(child: CircularProgressIndicator());
        final projects = state.data!;
        if (projects.isEmpty)
          return const Center(child: Text('No drawings in the vault'));
        return LayoutBuilder(
          builder: (context, bounds) {
            final masonry = GalleryMasonryDelegate.forViewport(
              bounds,
              preferredWidth: widget.cardWidth,
              scaledCaption: MediaQuery.textScalerOf(context).scale(36),
              artworkRatios: projects.map((p) => p.aspectRatio),
              previewSize: widget.previewSize,
              requireCaption: true,
            );
            return GalleryPinch(
              cache: inspection,
              enabled: !busy,
              child: GridView.builder(
              padding: EdgeInsets.symmetric(vertical: masonry.gap),
              gridDelegate: masonry,
              itemCount: projects.length,
              itemBuilder: (_, index) {
                final project = projects[index];
                return Material(
                  clipBehavior: Clip.antiAlias,
                  borderRadius: BorderRadius.circular(12),
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: PinchArtwork(
                          key: ValueKey(project.id),
                          project: project,
                          open: () => open(project),
                          cache: inspection,
                          enabled: !busy,
                        ),
                      ),
                      SizedBox(
                        height: masonry.caption,
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: busy ? null : () => open(project),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text(
                                    project.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Return to gallery',
                              icon: const TipIcon(Icons.drive_file_move_outlined),
                              onPressed: busy ? null : () => restore(project),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
              ),
            );
          },
        );
      },
    ),
  );
}
