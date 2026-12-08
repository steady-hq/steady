import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../copy/templates.dart';
import '../insights/insights_inputs.dart';
import 'clinic_report.dart';

/// Turns a [ClinicReport] into PDF bytes, with [name] in the header when
/// given. Lives in the app, which owns the PDF layout.
typedef ClinicReportRenderer = Future<List<int>> Function(
  ClinicReport report, {
  String? name,
});

/// The source name to print for the active source, if any.
typedef SourceNamer = String? Function(SourceId? id);

/// Hands a file to the platform share sheet.
abstract interface class ReportSharer {
  /// Opens the share sheet; true when the person shared the file, false
  /// when they closed the sheet without sharing.
  Future<bool> share(
    List<int> bytes, {
    required String fileName,
    required String subject,
  });
}

/// The report's default period: the last 14 days with today, the window
/// most glucose reports use.
TimeRange lastFourteenDays(DateTime now) {
  final today = startOfDay(now.toLocal());
  return TimeRange(DateTime(today.year, today.month, today.day - 13), now);
}

@immutable
final class ReportState {
  const ReportState({this.sharing = false, this.shareError});

  final bool sharing;

  /// Set when the last share failed.
  final String? shareError;

  @override
  bool operator ==(Object other) =>
      other is ReportState &&
      other.sharing == sharing &&
      other.shareError == shareError;

  @override
  int get hashCode => Object.hash(sharing, shareError);
}

/// Shares the report for a period in one go: loads that period
/// and the one before it, builds the [ClinicReport], renders the PDF with
/// the name from Settings, and opens the share sheet.
final class ReportCubit extends Cubit<ReportState> {
  ReportCubit({
    required this.inputs,
    required this.render,
    required this.sharer,
    required this.sourceName,
    this.use24h = true,
  }) : super(const ReportState());

  final InsightsInputs inputs;
  final ClinicReportRenderer render;
  final ReportSharer sharer;
  final SourceNamer sourceName;
  final bool use24h;

  /// Builds the report for [period] (cut at now), compared with as many
  /// days just before it. Exposed for tests; [share] uses it.
  Future<ClinicReport> build(TimeRange period) async {
    final now = inputs.clock();
    if (period.end.isAfter(now)) period = TimeRange(period.start, now);
    final first = period.start.toLocal();
    final days = (period.duration.inHours / 24).ceil();
    final data = await inputs.load(
      TimeRange(DateTime(first.year, first.month, first.day - days), now),
    );
    return ClinicReport.compute(
      data: data,
      period: period,
      now: now,
      sourceName: sourceName(data.settings.activeSource),
      use24h: use24h,
    );
  }

  /// Makes the PDF for [period] and opens the share sheet. Does nothing
  /// while a share is running; says so when there are no readings.
  /// Returns true when the report was shared.
  Future<bool> share(TimeRange period) async {
    if (state.sharing) return false;
    emit(const ReportState(sharing: true));
    try {
      final report = await build(period);
      if (!report.hasData) {
        if (!isClosed) {
          emit(const ReportState(shareError: Templates.reportNoData));
        }
        return false;
      }
      final settings = await inputs.settings.read();
      final name = settings.reportName.trim();
      final bytes = await render(report, name: name.isEmpty ? null : name);
      final shared = await sharer.share(
        bytes,
        fileName: report.fileName,
        subject: report.subject,
      );
      if (!isClosed) emit(const ReportState());
      return shared;
    } on Object {
      if (!isClosed) {
        emit(const ReportState(shareError: Templates.reportShareFailed));
      }
      return false;
    }
  }

  /// Clears a shown error, e.g. when the period changes.
  void clearError() {
    if (state.shareError != null) emit(const ReportState());
  }
}
