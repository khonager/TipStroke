import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'vault_passcode.dart';

/// The keyboard stays on the credential dialog for retries and confirmation.
Future<bool> promptVaultPasscode(
  BuildContext context,
  VaultPasscode code, {
  bool configure = false,
}) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => VaultPasscodeDialog(code, configure),
    ) ??
    false;

class VaultPasscodeDialog extends StatefulWidget {
  const VaultPasscodeDialog(
    this.code,
    this.configure, {
    super.key,
    this.onClose,
  });
  final ValueChanged<bool>? onClose;
  final VaultPasscode code;
  final bool configure;
  @override
  State<VaultPasscodeDialog> createState() => VaultPasscodeDialogState();
}

enum _Stage { unlock, current, choose, confirm, recovery }

class VaultPasscodeDialogState extends State<VaultPasscodeDialog> {
  final input = TextEditingController();
  late _Stage stage = widget.configure ? _Stage.current : _Stage.unlock;
  String? previous, chosen, error;
  bool busy = false, recovering = false;
  Duration? remaining;
  Timer? refresh;

  @override
  void initState() {
    super.initState();
    if (widget.configure) _checkExisting();
  }

  Future<void> _checkExisting() async {
    busy = true;
    try {
      final exists = await widget.code.enabled;
      if (mounted)
        setState(() => stage = exists ? _Stage.current : _Stage.choose);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    refresh?.cancel();
    input.dispose();
    super.dispose();
  }

  void close(bool success) {
    final callback = widget.onClose;
    if (callback == null) {
      Navigator.pop(context, success);
    } else {
      callback(success);
    }
  }

  Future<void> recovery({bool start = false, bool cancel = false}) async {
    if (busy) return;
    refresh?.cancel();
    setState(() {
      stage = _Stage.recovery;
      busy = true;
      error = null;
    });
    try {
      if (cancel) await widget.code.cancelRecovery();
      final left = start
          ? await widget.code.startRecovery()
          : await widget.code.remaining();
      if (!mounted) return;
      setState(() => remaining = left);
      if (left != null && left > Duration.zero) {
        refresh = Timer(
          left < const Duration(minutes: 1) ? left : const Duration(minutes: 1),
          recovery,
        );
      }
    } on PlatformException catch (e) {
      if (mounted)
        setState(() => error = e.message ?? 'Could not start recovery.');
    } catch (_) {
      if (mounted)
        setState(() => error = 'Could not read the recovery request.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit({bool remove = false}) async {
    if (busy) return;
    final value = input.text;
    if (value.length < 6) {
      setState(() => error = 'Enter 6 to 12 digits.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      switch (stage) {
        case _Stage.unlock:
        case _Stage.current:
          final valid = remove
              ? await widget.code.remove(value)
              : await widget.code.verify(value);
          if (!mounted) return;
          if (!valid) {
            setState(() => error = 'Incorrect passcode.');
            input.clear();
          } else if (stage == _Stage.unlock || remove) {
            close(true);
          } else {
            previous = value;
            setState(() => stage = _Stage.choose);
            input.clear();
          }
        case _Stage.choose:
          chosen = value;
          setState(() => stage = _Stage.confirm);
          input.clear();
        case _Stage.confirm:
          if (value != chosen) {
            setState(() {
              stage = _Stage.choose;
              error = 'Passcodes differed. Choose the code again.';
            });
            input.clear();
            return;
          }
          if (recovering) {
            if (!await widget.code.recover(value)) {
              if (mounted)
                setState(() {
                  stage = _Stage.recovery;
                  remaining = null;
                  error = 'This reset is no longer active.';
                });
              return;
            }
          } else if (previous == null) {
            await widget.code.enable(value);
          } else if (!await widget.code.change(previous!, value)) {
            throw StateError('The passcode has changed. Open settings again.');
          }
          if (mounted) close(true);
        case _Stage.recovery:
          return;
      }
    } catch (e) {
      if (mounted)
        setState(
          () => error = 'Could not update or verify the vault passcode.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(switch (stage) {
      _Stage.unlock => 'Unlock vault',
      _Stage.current => 'Current vault passcode',
      _Stage.choose => 'Choose vault passcode',
      _Stage.confirm => 'Confirm vault passcode',
      _Stage.recovery => 'Reset vault passcode',
    }),
    content: stage == _Stage.recovery
        ? Text(
            error ??
                (remaining == null
                    ? 'Start a 24-hour wait to choose a new vault passcode. You can cancel the request here or from its notification.'
                    : remaining == Duration.zero
                    ? 'You can now choose a new vault passcode.'
                    : 'Reset available in ${(remaining!.inSeconds / 60).ceil()} minutes. Your drawings stay in the vault.'),
          )
        : TextField(
            controller: input,
            autofocus: true,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            keyboardType: TextInputType.number,
            maxLength: 12,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => submit(),
            decoration: InputDecoration(
              labelText: 'Vault passcode',
              helperText: stage != _Stage.choose
                  ? null
                  : VaultPasscode.localOnly
                  ? 'Use 6 to 12 digits. There is no passcode reset on this device.'
                  : 'Use 6 to 12 digits. This code replaces device unlock for the vault.',
              helperMaxLines: 3,
              errorText: error,
            ),
          ),
    actions: [
      if (stage == _Stage.unlock && !VaultPasscode.localOnly)
        TextButton(
          onPressed: busy ? null : recovery,
          child: const Text('Forgot passcode?'),
        ),
      if (stage == _Stage.recovery && remaining != null)
        TextButton(
          onPressed: busy ? null : () => recovery(cancel: true),
          child: const Text('Cancel reset'),
        ),
      if (widget.configure && stage == _Stage.current && !VaultPasscode.localOnly)
        TextButton(
          onPressed: busy ? null : () => submit(remove: true),
          child: const Text('Remove passcode'),
        ),
      TextButton(
        onPressed: busy ? null : () => close(false),
        child: const Text('Cancel'),
      ),
      if (stage == _Stage.recovery &&
          (remaining == null || remaining == Duration.zero))
        FilledButton(
          onPressed: busy
              ? null
              : () {
                  if (remaining == null) {
                    recovery(start: true);
                  } else {
                    setState(() {
                      recovering = true;
                      stage = _Stage.choose;
                      input.clear();
                      error = null;
                    });
                  }
                },
          child: Text(
            remaining == null ? 'Start 24-hour wait' : 'Choose new passcode',
          ),
        ),
      if (stage != _Stage.recovery)
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(
            stage == _Stage.unlock
                ? 'Unlock'
                : stage == _Stage.confirm
                ? 'Save'
                : 'Continue',
          ),
        ),
    ],
  );
}
