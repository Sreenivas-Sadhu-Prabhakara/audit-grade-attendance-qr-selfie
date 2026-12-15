import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/chain.dart';

/// Everything this app writes to the phone, in one place.
///
/// Three things live here and nothing else: the attendance document, the
/// selfie files, and the export files. All of them sit inside the app's own
/// private documents directory, which on Android is the app's internal storage
/// and on iOS is the app container — not the shared gallery, not the public
/// Downloads folder. The README names exactly who can read them.
///
/// The root directory is injectable so that tests can use a temporary folder
/// instead of the device's.
class LocalFiles {
  LocalFiles(this.root);

  /// Opens the real directory on the phone.
  static Future<LocalFiles> open() async =>
      LocalFiles(await getApplicationDocumentsDirectory());

  final Directory root;

  /// The attendance document: sessions, the record chain, the parameter set.
  File get documentFile => File('${root.path}/attendance-log.v1.json');

  Directory get evidenceDirectory => Directory('${root.path}/evidence');

  Directory get exportDirectory => Directory('${root.path}/exports');

  /// Reads the document, or `null` when there is none yet.
  Future<String?> loadDocument() async {
    final file = documentFile;
    if (!file.existsSync()) return null;
    return file.readAsString();
  }

  /// Writes the document to a temporary name and renames it over the old one,
  /// so a phone that dies mid-write leaves either the old document or the new
  /// one — never half of either.
  Future<void> saveDocument(String json) async {
    final temp = File('${documentFile.path}.writing');
    await temp.writeAsString(json, flush: true);
    await temp.rename(documentFile.path);
  }

  /// Stores a selfie under the hash of its own bytes and returns that hash.
  ///
  /// The file name is the content address and **never** a trainee code, a name
  /// or a date: a file name is read by every backup, indexer and file manager
  /// the phone has. Re-saving the same photograph is a no-op.
  Future<String> saveSelfie(List<int> bytes) async {
    final hash = hashBytes(bytes);
    await evidenceDirectory.create(recursive: true);
    final file = selfieFile(hash);
    if (!file.existsSync()) await file.writeAsBytes(bytes, flush: true);
    return hash;
  }

  File selfieFile(String sha256) =>
      File('${evidenceDirectory.path}/selfie-$sha256.jpg');

  /// Deletes the selfies named, and reports how many went. The attendance
  /// records keep their hashes, so the chain still verifies afterwards.
  Future<int> purgeSelfies(Iterable<String> hashes) async {
    var gone = 0;
    for (final hash in hashes) {
      final file = selfieFile(hash);
      if (file.existsSync()) {
        await file.delete();
        gone++;
      }
    }
    return gone;
  }

  /// How much selfie data is sitting on the phone, for the settings screen.
  Future<int> evidenceBytes() async {
    final dir = evidenceDirectory;
    if (!dir.existsSync()) return 0;
    var total = 0;
    await for (final entity in dir.list()) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }

  /// Writes an export file and returns it. Nothing is sent anywhere: this is a
  /// file on the phone until the coordinator hands it over.
  Future<File> writeExport(String fileName, String contents) async {
    await exportDirectory.create(recursive: true);
    final file = File('${exportDirectory.path}/$fileName');
    await file.writeAsString(contents, flush: true);
    return file;
  }

  /// Opens the system share sheet so the coordinator can pass the export to
  /// whoever is collecting it. The app itself has no network access and sends
  /// nothing.
  Future<void> handOver(File file, {required String subject}) =>
      SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path)],
          subject: subject,
          title: subject,
        ),
      );

  /// Reads a file the coordinator picked for import. Returns `null` when it
  /// cannot be read at all, which the caller reports rather than treating as
  /// an empty log.
  Future<String?> readText(String path) async {
    final file = File(path);
    if (!file.existsSync()) return null;
    try {
      return await file.readAsString(encoding: utf8);
    } on FileSystemException {
      return null;
    }
  }
}
