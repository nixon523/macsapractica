import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/asset_delete_request.dart';

class AssetDeleteRequestModel extends AssetDeleteRequest {
  const AssetDeleteRequestModel({
    required super.id,
    required super.assetId,
    required super.assetName,
    required super.areaId,
    required super.status,
    required super.reason,
    required super.requestedByUserId,
    required super.requestedByUserName,
    required super.requestedAt,
    required super.subtreeCount,
    super.decidedByUserId,
    super.decidedByUserName,
    super.decidedAt,
    super.decisionReason,
  });

  factory AssetDeleteRequestModel.fromJson(
    Map<String, dynamic> map, [
    String? docId,
  ]) {
    DateTime? parseDate(dynamic d) {
      if (d == null) return null;
      if (d is DateTime) return d;
      try {
        return (d as dynamic).toDate();
      } catch (_) {
        if (d is String) return DateTime.tryParse(d);
      }
      return null;
    }

    final id = docId ??
        (map['SolicitudId'] ??
                map['solicitudId'] ??
                map['requestId'] ??
                map['RequestId'] ??
                map['id'] ??
                '')
            ?.toString() ??
        '';

    final statusStr = (map['Estado'] ??
            map['estado'] ??
            map['status'] ??
            map['Status'] ??
            'pending')
        .toString();
    final status = DeletionRequestStatus.values.firstWhere(
      (e) => e.name.toLowerCase() == statusStr.toLowerCase(),
      orElse: () => DeletionRequestStatus.pending,
    );

    final subtreeVal = map['CantidadSubarbol'] ??
        map['cantidadSubarbol'] ??
        map['subtreeCount'] ??
        map['SubtreeCount'];
    final parsedSubtree = subtreeVal == null
        ? 1
        : (subtreeVal is int
            ? subtreeVal
            : int.tryParse(subtreeVal.toString()) ?? 1);
    final subtreeCount = parsedSubtree > 0 ? parsedSubtree : 1;

    final rawDecidedBy = (map['DecididoPorNombreUsuario'] ??
            map['decididoPorNombreUsuario'] ??
            map['decidedByUserName'] ??
            map['DecidedByUserName'])
        ?.toString();
    final rawDecisionReason = (map['MotivoDecision'] ??
            map['motivoDecision'] ??
            map['decisionReason'] ??
            map['DecisionReason'] ??
            map['resolutionReason'])
        ?.toString();

    return AssetDeleteRequestModel(
      id: id,
      assetId: (map['CodigoActivo'] ??
              map['codigoActivo'] ??
              map['assetId'] ??
              map['AssetCode'] ??
              map['assetCode'] ??
              '')
          .toString(),
      assetName: TextSanitizer.fixEncoding(
        (map['NombreActivo'] ??
                map['nombreActivo'] ??
                map['assetName'] ??
                map['AssetName'] ??
                '')
            .toString(),
      ),
      areaId: (map['AreaId'] ?? map['areaId'] ?? '').toString(),
      status: status,
      reason: TextSanitizer.fixEncoding(
        (map['Motivo'] ?? map['motivo'] ?? map['reason'] ?? map['Reason'] ?? '')
            .toString(),
      ),
      requestedByUserId: (map['SolicitadoPorUsuarioId'] ??
              map['solicitadoPorUsuarioId'] ??
              map['requestedByUserId'] ??
              map['RequestedByUserId'] ??
              '')
          .toString(),
      requestedByUserName: TextSanitizer.fixEncoding(
        (map['SolicitadoPorNombreUsuario'] ??
                map['solicitadoPorNombreUsuario'] ??
                map['requestedByUserName'] ??
                map['RequestedByUserName'] ??
                '')
            .toString(),
      ),
      requestedAt: parseDate(
        map['SolicitadoEn'] ??
            map['solicitadoEn'] ??
            map['requestedAt'] ??
            map['RequestedAt'],
      ),
      subtreeCount: subtreeCount,
      decidedByUserId: (map['DecididoPorUsuarioId'] ??
              map['decididoPorUsuarioId'] ??
              map['decidedByUserId'] ??
              map['DecidedByUserId'])
          ?.toString(),
      decidedByUserName:
          rawDecidedBy != null ? TextSanitizer.fixEncoding(rawDecidedBy) : null,
      decidedAt: parseDate(
        map['DecididoEn'] ??
            map['decididoEn'] ??
            map['decidedAt'] ??
            map['DecidedAt'],
      ),
      decisionReason: rawDecisionReason != null
          ? TextSanitizer.fixEncoding(rawDecisionReason)
          : null,
    );
  }

  factory AssetDeleteRequestModel.fromFirestore(
    Map<String, dynamic> map,
    String docId,
  ) {
    return AssetDeleteRequestModel.fromJson(map, docId);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'assetCode': assetId,
      'assetName': assetName,
      'areaId': areaId,
      'status': status.name,
      'reason': reason,
      'requestedByUserId': requestedByUserId,
      'requestedByUserName': requestedByUserName,
      'subtreeCount': subtreeCount,
      if (decidedByUserId != null) 'decidedByUserId': decidedByUserId,
      if (decidedByUserName != null) 'decidedByUserName': decidedByUserName,
      if (decisionReason != null) 'decisionReason': decisionReason,
    };
  }
}
