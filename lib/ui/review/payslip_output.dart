import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/models.dart';
import '../../export/payslip_pdf.dart';

enum PayslipPaper { print, pdf, mail }

/// Prints the lönebesked, saves it as a PDF file or mails it to the employee. [earlier] are the year's
/// payslips up to this payout, for the totals so far.
Future<void> outputPayslip(BuildContext context, Payslip p, PayslipPaper way,
    {required BusinessProfile company, required List<Payslip> earlier}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final name = 'lonebesked_${p.payoutDate}.pdf';
    if (way == PayslipPaper.print) {
      await Printing.layoutPdf(format: PdfPageFormat.a4, name: name, onLayout: (_) => payslipPdf(p, company, earlier: earlier));
      return;
    }
    if (way == PayslipPaper.mail) {
      final file = File('${(await getTemporaryDirectory()).path}/$name');
      await file.writeAsBytes(await payslipPdf(p, company, earlier: earlier));
      final subject = 'Lönespecifikation ${p.payoutDate}';
      final body = 'Hej ${p.employeeName},\n\nHär kommer din lönespecifikation för utbetalningen ${p.payoutDate}.\n\n${company.name}';
      try {
        // The address is typed in the mail app; the app keeps none.
        await FlutterEmailSender.send(Email(subject: subject, body: body, attachmentPaths: [file.path]));
      } catch (_) {
        // No mail app: the share menu still lists the apps that can send the file.
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: subject, text: body));
      }
      return;
    }
    final uri = await FilePicker.saveFile(
        dialogTitle: 'Spara lönebesked', fileName: name, bytes: await payslipPdf(p, company, earlier: earlier));
    if (uri != null) messenger.showSnackBar(const SnackBar(content: Text('PDF-filen har sparats.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Lönebeskedet kunde inte skapas: $e')));
  }
}
