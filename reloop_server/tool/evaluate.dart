// Run from reloop_server: dart run tool/evaluate.dart [flat TrashNet directory]
// The default directory is TRASHNET_TEST_DIR. No database, network or API key.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:reloop_server/src/fallback.dart';
import 'package:reloop_server/src/forest.dart';

// Pin the complete input corpus, not just the files selected for evaluation.
const _manifest =
    'a10eb71a1c75b86bb38c3a224ba21176921e61f925264d0d3f82600ff1adc65b';
final _filename = RegExp(
  r'^(cardboard|glass|metal|paper|plastic|trash)([1-9][0-9]*)\.jpg$',
);
int _number(String name) => int.parse(_filename.firstMatch(name)![2]!);
String _category(String name) =>
    labels.singleWhere((s) => name.startsWith(s.toLowerCase()));

typedef Sample = ({String actual, String predicted, int us});
typedef Split = ({
  int training,
  int uniqueTraining,
  List<String> clean,
  List<String> crossSplit,
  List<String> repeatedTest,
});

// Match tools/train.py. Exclude every test member of a duplicate group rather
// than arbitrarily credit one of the labels. Hashes do not detect near copies.
Split auditSplit(Map<String, String> digests) {
  final training = <String>{};
  final test = <String, List<String>>{};
  var count = 0;
  for (final entry in digests.entries) {
    if (_number(entry.key) % 5 == 1) {
      (test[entry.value] ??= []).add(entry.key);
    } else {
      count++;
      training.add(entry.value);
    }
  }
  final clean = <String>[], crossSplit = <String>[], repeatedTest = <String>[];
  for (final group in test.entries) {
    if (training.contains(group.key)) {
      crossSplit.addAll(group.value);
    } else if (group.value.length > 1) {
      repeatedTest.addAll(group.value);
    } else {
      clean.add(group.value.single);
    }
  }
  return (
    training: count,
    uniqueTraining: training.length,
    clean: clean,
    crossSplit: crossSplit,
    repeatedTest: repeatedTest,
  );
}

Map<String, dynamic> summarize(Iterable<Sample> rows) {
  final times = <int>[];
  final counts = {
    for (final label in labels)
      if (label != 'Trash') label: 0,
    'Unknown': 0,
  };
  var correct = 0;
  for (final r in rows) {
    times.add(r.us);
    counts[r.predicted] = counts[r.predicted]! + 1;
    if (r.predicted == r.actual) correct++;
  }
  times.sort();
  final total = times.length;
  final accepted = total - counts['Unknown']!;
  double? ms(double q) =>
      total == 0 ? null : times[(q * total).ceil() - 1] / 1000;
  return {
    'n': total,
    'accepted': accepted,
    'correct': correct,
    'abstained': total - accepted,
    'acceptedAccuracy': accepted == 0 ? null : correct / accepted,
    'recall': total == 0 ? null : correct / total,
    'coverage': total == 0 ? null : accepted / total,
    'predictions': counts,
    'p50Ms': ms(.5),
    'p95Ms': ms(.95),
    'p99Ms': ms(.99),
  };
}

void main(List<String> args) {
  final path = args.isEmpty
      ? Platform.environment['TRASHNET_TEST_DIR']
      : args.first;
  if (args.length > 1 ||
      path == null ||
      path.isEmpty ||
      !Directory(path).existsSync()) {
    stderr.writeln(
      'Provide a complete flat TrashNet directory as argument or TRASHNET_TEST_DIR.',
    );
    exitCode = 64;
    return;
  }
  final files = <String, File>{};
  for (final file in Directory(
    path,
  ).listSync(followLinks: false).whereType<File>()) {
    final name = file.uri.pathSegments.last;
    if (_filename.hasMatch(name)) files[name] = file;
  }
  final digests = {
    for (final name in files.keys.toList()..sort())
      name: sha256.convert(files[name]!.readAsBytesSync()).toString(),
  };
  final manifest = sha256
      .convert(
        utf8.encode(digests.entries.map((e) => '${e.key}:${e.value}\n').join()),
      )
      .toString();
  final split = auditSplit(digests);
  if (manifest != _manifest) {
    stderr.writeln(
      'Incomplete or changed corpus (${files.length} photos, ${split.crossSplit.length} overlaps). Refusing unverified scores.',
    );
    exitCode = 65;
    return;
  }
  final rows = <String, Sample>{};
  for (final name in split.clean) {
    final data = files[name]!.readAsBytesSync();
    if (sha256.convert(data).toString() != digests[name])
      throw StateError('Input changed during evaluation');
    final timer = Stopwatch()..start();
    final result = classify(data);
    timer.stop();
    rows[name] = (
      actual: _category(name),
      predicted: result['materialCategory'] as String,
      us: timer.elapsedMicroseconds,
    );
  }
  final materials = rows.values.where((r) => r.actual != 'Trash');
  final trash = rows.values.where((r) => r.actual == 'Trash');
  final refused = trash.where((r) => r.predicted == 'Unknown').length;
  final predictions = rows.entries
      .map((e) => '${e.key}:${e.value.predicted}\n')
      .join();
  print(
    const JsonEncoder.withIndent('  ').convert({
      'provider': 'ReLoop classifier',
      'forestSha256': sha256
          .convert(gzip.decode(base64Decode(modelData)))
          .toString(),
      'manifestSha256': manifest,
      'predictionsSha256': sha256.convert(utf8.encode(predictions)).toString(),
      'split': {
        'rule':
            'number % 5 == 1; exclude identical JPEG bytes (not near duplicates)',
        'training': split.training,
        'uniqueTraining': split.uniqueTraining,
        'heldOut': files.length - split.training,
        'excludedTrainingOverlap': split.crossSplit,
        'excludedRepeatedTest': split.repeatedTest,
        'evaluated': rows.length,
      },
      'timing':
          'Dart classify(bytes) including decode and first call, excluding file I/O; nearest rank',
      'metrics':
          'Rows by actual class, predictions by column. Accuracy = correct / accepted; recall = correct / n; coverage = accepted / n. Trash is a rejection control, not a prediction.',
      'materials': summarize(materials),
      'byCategory': {
        for (final label in labels)
          if (label != 'Trash')
            label: summarize(materials.where((r) => r.actual == label)),
      },
      'trashControl': {
        ...summarize(trash)
          ..remove('recall')
          ..remove('acceptedAccuracy')
          ..remove('correct'),
        'rejectionRate': refused / trash.length,
      },
      'legacy50': summarize(
        rows.entries
            .where((e) => e.value.actual != 'Trash' && _number(e.key) <= 46)
            .map((e) => e.value),
      ),
      'materialsOutsideLegacy50': summarize(
        rows.entries
            .where((e) => e.value.actual != 'Trash' && _number(e.key) > 46)
            .map((e) => e.value),
      ),
    }),
  );
}
