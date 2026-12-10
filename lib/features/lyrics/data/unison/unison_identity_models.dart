/// BetterLyrics / Unison ECDSA P-256 クライアント識別子。
class UnisonKeyIdentity {
  const UnisonKeyIdentity({
    required this.keyId,
    required this.publicKey,
    required this.privateKey,
    required this.createdAt,
    this.certificate,
  });

  final String keyId;
  final Map<String, dynamic> publicKey;
  final Map<String, dynamic> privateKey;
  final int createdAt;
  final String? certificate;

  /// UI 表示用の短縮 Key ID（先頭 8 文字 + 末尾 8 文字）。
  String get shortKeyId {
    if (keyId.length <= 16) return keyId;
    return '${keyId.substring(0, 8)}…${keyId.substring(keyId.length - 8)}';
  }

  Map<String, dynamic> toStorageJson() {
    return {
      'keyId': keyId,
      'publicKey': publicKey,
      'privateKey': privateKey,
      'createdAt': createdAt,
      if (certificate != null && certificate!.isNotEmpty)
        'certificate': certificate,
    };
  }

  /// BetterLyrics 拡張互換のエクスポート JSON マップ（version: 1）。
  Map<String, dynamic> toExportJson({int? exportedAt}) {
    return {
      'version': 1,
      'keyId': keyId,
      'publicKey': publicKey,
      'privateKey': privateKey,
      'exportedAt': exportedAt ?? DateTime.now().millisecondsSinceEpoch,
      if (certificate != null && certificate!.isNotEmpty)
        'certificate': certificate,
    };
  }

  factory UnisonKeyIdentity.fromStorageJson(Map<String, dynamic> json) {
    final pub = json['publicKey'];
    final priv = json['privateKey'];
    return UnisonKeyIdentity(
      keyId: json['keyId'] as String? ?? '',
      publicKey: pub is Map ? Map<String, dynamic>.from(pub) : const {},
      privateKey: priv is Map ? Map<String, dynamic>.from(priv) : const {},
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      certificate: json['certificate'] as String?,
    );
  }
}

/// Unison サーバー向けの署名済みリクエストペイロード。
class UnisonSignedEnvelope {
  const UnisonSignedEnvelope({
    required this.payload,
    required this.signature,
    required this.publicKey,
  });

  final Map<String, dynamic> payload;
  final String signature;
  final Map<String, dynamic> publicKey;

  Map<String, dynamic> toRequestBody({required bool includePublicKey}) {
    return {
      'payload': payload,
      'signature': signature,
      if (includePublicKey) 'publicKey': publicKey,
    };
  }
}
