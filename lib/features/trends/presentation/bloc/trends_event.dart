part of 'trends_bloc.dart';

abstract class TrendsEvent extends Equatable {
  const TrendsEvent();

  @override
  List<Object?> get props => [];
}

class LoadTrendsEvent extends TrendsEvent {
  /// Window in days: 7, 30, 90, 0 for all history, or -1 with custom dates.
  final int rangeDays;
  final DateTime? customStart;
  final DateTime? customEnd;

  const LoadTrendsEvent({this.rangeDays = 7, this.customStart, this.customEnd});

  @override
  List<Object?> get props => [rangeDays, customStart, customEnd];
}
