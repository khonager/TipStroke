part of 'sample_drawings.dart';

/// A bundled asset cannot move into Trash. Give Trash an ordinary restorable
/// project with a fresh ID first. Only then hide the sample in this gallery.
/// A crash can leave a second copy but must never remove the sole edited copy.
extension SampleVisibility on SampleLibrary {
  File _hidden(SampleDrawing sample) =>
      File('${store.root.path}/sample-${sample.name}.hidden');

  // The legacy samples.removed marker implied deletion of the whole
  // working directory on launch. Never set that marker in a new build.
  File get _stackHidden => File('${store.root.path}/samples.hidden');

  Future<void> hideSampleStack() async {
    await _stackHidden.create();
    visible = false;
  }

  bool get canRestoreSamples =>
      !visible || entries.length < SampleDrawing.values.length;

  Future<void> loadSampleVisibility() async {
    entries.clear();
    for (final sample in SampleDrawing.values) {
      if (!await _hidden(sample).exists()) entries[sample.id] = sample;
    }
    if (entries.isEmpty || await _stackHidden.exists()) visible = false;
  }

  Future<void> restoreSampleVisibility() async {
    if (await _stackHidden.exists()) await _stackHidden.delete();
    for (final sample in SampleDrawing.values) {
      final marker = _hidden(sample);
      if (await marker.exists()) await marker.delete();
    }
  }

  Future<void> trashSample(SampleDrawing sample) async {
    if (!visible || !entries.containsKey(sample.id)) {
      throw const FormatException('This sample has moved.');
    }
    final copy = await saveCopy(sample);
    await store.rename(copy, sample.title);
    await store.move(copy, toTrash: true);
    await _hidden(sample).create();
    entries.remove(sample.id);
    if (entries.isEmpty) visible = false;
  }
}
