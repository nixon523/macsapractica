import '../../../../core/utils/text_sanitizer.dart';
import '../../domain/entities/asset_attribute_definition.dart';

class AssetAttributeDefinitionModel extends AssetAttributeDefinition {
  const AssetAttributeDefinitionModel({
    required super.id,
    required super.name,
    super.description,
    super.defaultUnitId,
    super.defaultUnitCode,
    super.defaultUnitName,
    super.isActive = true,
  });

  factory AssetAttributeDefinitionModel.fromJson(Map<String, dynamic> json) {
    final rawDefaultUnitId = json['defaultUnitId'] ?? json['UnidadMedidaIdDefecto'];
    final defaultUnitId = rawDefaultUnitId != null
        ? (rawDefaultUnitId is int
            ? rawDefaultUnitId
            : int.tryParse(rawDefaultUnitId.toString()))
        : null;

    final rawDesc = json['description']?.toString() ?? json['Descripcion']?.toString();
    final rawUnitCode = json['defaultUnitCode']?.toString();
    final rawUnitName = json['defaultUnitName']?.toString();

    return AssetAttributeDefinitionModel(
      id: json['id'] is int
          ? json['id'] as int
          : int.tryParse(json['id']?.toString() ?? json['AtributoId']?.toString() ?? '0') ?? 0,
      name: TextSanitizer.fixEncoding((json['name'] ?? json['Nombre'] ?? '').toString()).trim(),
      description: rawDesc != null ? TextSanitizer.fixEncoding(rawDesc) : null,
      defaultUnitId: defaultUnitId,
      defaultUnitCode: rawUnitCode != null ? TextSanitizer.fixEncoding(rawUnitCode) : null,
      defaultUnitName: rawUnitName != null ? TextSanitizer.fixEncoding(rawUnitName) : null,
      isActive: json['isActive'] == true ||
          json['Activo'] == true ||
          json['isActive'] == 1 ||
          json['Activo'] == 1,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'defaultUnitId': defaultUnitId,
      'defaultUnitCode': defaultUnitCode,
      'defaultUnitName': defaultUnitName,
      'isActive': isActive,
    };
  }
}
