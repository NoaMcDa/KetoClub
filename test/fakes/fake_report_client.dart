import 'package:ketoclub/models/dish_report.dart';
import 'package:ketoclub/models/moderation.dart';
import 'package:ketoclub/models/venue.dart';
import 'package:ketoclub/services/community/report_client.dart';

/// A [ReportClient] that records every report and answers [answer].
final class FakeReportClient implements ReportClient {
  /// A configured client; [isConfigured] false answers like a build with
  /// no backend.
  new({this.isConfigured = true});

  @override
  bool isConfigured;

  /// What every report answers; set it between calls to change it.
  ReportResult answer = const ReportSent();

  /// The restaurant reports, in order.
  final List<(VenueRef, ReportReason)> restaurantReports =
      <(VenueRef, ReportReason)>[];

  /// The contribution reports, in order.
  final List<(String, ReportReason)> contributionReports =
      <(String, ReportReason)>[];

  @override
  Future<ReportResult> reportRestaurant(
    VenueRef restaurant,
    ReportReason reason,
  ) async {
    restaurantReports.add((restaurant, reason));
    return answer;
  }

  @override
  Future<ReportResult> reportContribution(
    String contributionId,
    ReportReason reason,
  ) async {
    contributionReports.add((contributionId, reason));
    return answer;
  }

  /// The dish reports, in order.
  final List<DishReport> dishReports = <DishReport>[];

  @override
  Future<ReportResult> reportDish(DishReport report) async {
    dishReports.add(report);
    return answer;
  }
}
