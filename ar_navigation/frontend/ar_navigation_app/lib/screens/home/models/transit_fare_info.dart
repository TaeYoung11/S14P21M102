class TransitFareInfo {
  const TransitFareInfo({
    this.currentFare,
    this.totalFare,
    this.transferCount,
    this.subwayTransferCount,
    this.busTransferCount,
  });

  final int? currentFare;
  final int? totalFare;
  final int? transferCount;
  final int? subwayTransferCount;
  final int? busTransferCount;

  factory TransitFareInfo.fromJson(Map<String, dynamic> json) {
    int? parseInt(dynamic value) {
      if (value is int) {
        return value;
      }
      if (value is num) {
        return value.toInt();
      }
      if (value is String) {
        return int.tryParse(value.replaceAll(',', '').trim());
      }
      return null;
    }

    return TransitFareInfo(
      currentFare: parseInt(json['currentFare'] ?? json['current_fare'] ?? json['현재요금']),
      totalFare: parseInt(json['totalFare'] ?? json['total_fare'] ?? json['총요금']),
      transferCount: parseInt(json['transferCount'] ?? json['transfer_count'] ?? json['환승횟수']),
      subwayTransferCount: parseInt(
        json['subwayTransferCount'] ??
            json['subway_transfer_count'] ??
            json['지하철환승횟수'],
      ),
      busTransferCount: parseInt(
        json['busTransferCount'] ?? json['bus_transfer_count'] ?? json['버스환승횟수'],
      ),
    );
  }

  bool get hasAnyValue =>
      currentFare != null ||
      totalFare != null ||
      transferCount != null ||
      subwayTransferCount != null ||
      busTransferCount != null;
}
