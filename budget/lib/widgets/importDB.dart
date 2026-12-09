import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/syncClient.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:universal_html/html.dart' as html;

class PickedWebFile {
  const PickedWebFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

// The file_picker package on web treats the window regaining focus as the picker
// being cancelled and gives up after one second. On mobile browsers the file
// is often not ready by then, which gives "No file selected" even though a file
// was chosen. Here we only complete once the change (or cancel) event fires.
Future<PickedWebFile?> pickFileWeb() {
  final Completer<PickedWebFile?> completer = Completer<PickedWebFile?>();
  final html.FileUploadInputElement input = html.FileUploadInputElement();
  input.multiple = false;
  input.style.display = 'none';
  html.document.body?.append(input);

  void finish(PickedWebFile? file) {
    input.remove();
    if (!completer.isCompleted) completer.complete(file);
  }

  input.addEventListener('change', (event) {
    final List<html.File>? files = input.files;
    if (files == null || files.isEmpty) {
      finish(null);
      return;
    }
    final html.File file = files.first;
    final html.FileReader reader = html.FileReader();
    reader.addEventListener('loadend', (event) {
      final dynamic result = reader.result;
      Uint8List? bytes;
      if (result is Uint8List) {
        bytes = result;
      } else if (result is ByteBuffer) {
        bytes = result.asUint8List();
      }
      finish(bytes == null ? null : PickedWebFile(file.name, bytes));
    });
    reader.addEventListener('error', (event) {
      finish(null);
    });
    reader.readAsArrayBuffer(file);
  });
  input.addEventListener('cancel', (event) {
    finish(null);
  });
  input.click();
  return completer.future;
}

Future<String?> importDBFileFromDevice(BuildContext context) async {
  String? fileName;
  Uint8List? fileBytes;

  if (kIsWeb) {
    PickedWebFile? picked = await pickFileWeb();
    fileName = picked?.name;
    fileBytes = picked?.bytes;
  } else {
    // Avoid using a file filter: PlatformException(FilePicker, Unsupported filter....
    FilePickerResult? result = await FilePicker.platform.pickFiles();
    if (result != null) {
      fileName = result.files.single.name;
      fileBytes = await File(result.files.single.path ?? "").readAsBytes();
    }
  }

  if (fileName == null || fileBytes == null) {
    openSnackbar(SnackbarMessage(
      title: "error-importing".tr(),
      description: "no-file-selected".tr(),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.warning_outlined
          : Icons.warning_rounded,
    ));
    return null;
  }

  if (fileName.endsWith('.sql') == false &&
      fileName.endsWith('.sqlite') == false) {
    openSnackbar(SnackbarMessage(
      title: "import-warning".tr(),
      description: "import-warning-description".tr(),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.warning_outlined
          : Icons.warning_rounded,
    ));
  }

  await cancelAndPreventSyncOperation();
  await overwriteDefaultDB(fileBytes);
  await resetLanguageToSystem(context);
  await updateSettings("databaseJustImported", true,
      pagesNeedingRefresh: [], updateGlobalState: false);
  return fileName;
}

Future importDB(BuildContext context, {ignoreOverwriteWarning = false}) async {
  dynamic result = ignoreOverwriteWarning == true
      ? true
      : await openPopup(
          context,
          icon: appStateSettings["outlinedIcons"]
              ? Icons.warning_outlined
              : Icons.warning_rounded,
          title: "data-overwrite-warning".tr(),
          description: "data-overwrite-warning-description".tr(),
          onCancel: () {
            popRoute(context, false);
          },
          onCancelLabel: "cancel".tr(),
          onSubmit: () {
            popRoute(context, true);
          },
          onSubmitLabel: "ok".tr(),
        );
  if (result == true) {
    await openPopup(
      context,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.file_open_outlined
          : Icons.file_open_rounded,
      title: "select-backup-file".tr(),
      description: "select-backup-file-description".tr(),
      onSubmit: () {
        popRoute(context);
      },
      onSubmitLabel: "ok".tr(),
    );
    await openLoadingPopupTryCatch(
      () async {
        return await importDBFileFromDevice(context);
      },
      onSuccess: (result) {
        if (result != null)
          restartAppPopup(
            context,
            description: kIsWeb
                ? "refresh-required-to-load-backup".tr()
                : "restart-required-to-load-backup".tr(),
            // codeBlock: result.toString(),
          );
      },
    );
  }
}

class ImportDB extends StatelessWidget {
  const ImportDB({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsContainer(
      onTap: () async {
        await importDB(context);
      },
      title: "import-data-file".tr(),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.download_outlined
          : Icons.download_rounded,
    );
  }
}
