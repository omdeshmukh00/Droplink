class IceServerModel {
  final List<String> urls;
  final String? username;
  final String? credential;

  IceServerModel({
    required this.urls,
    this.username,
    this.credential,
  });

  factory IceServerModel.fromJson(Map<String, dynamic> json) {
    List<String> parsedUrls = [];
    if (json['urls'] != null) {
      if (json['urls'] is List) {
        parsedUrls = (json['urls'] as List).map((e) => e.toString()).toList();
      } else if (json['urls'] is String) {
        parsedUrls = [json['urls'] as String];
      }
    } else if (json['url'] != null) {
      parsedUrls = [json['url'].toString()];
    }

    return IceServerModel(
      urls: parsedUrls,
      username: json['username'] as String?,
      credential: json['credential'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'urls': urls,
    };
    if (username != null) map['username'] = username;
    if (credential != null) map['credential'] = credential;
    return map;
  }
}

class WebRtcConfigModel {
  final bool success;
  final List<IceServerModel> iceServers;
  final bool isTurnOnlyMode;

  WebRtcConfigModel({
    required this.success,
    required this.iceServers,
    required this.isTurnOnlyMode,
  });

  factory WebRtcConfigModel.fromJson(Map<String, dynamic> json) {
    final data = json['data'] as Map<String, dynamic>? ?? {};
    final iceList = data['iceServers'] as List<dynamic>? ?? [];

    final servers = iceList
        .whereType<Map<String, dynamic>>()
        .map((s) => IceServerModel.fromJson(s))
        .toList();

    return WebRtcConfigModel(
      success: json['success'] == true,
      iceServers: servers,
      isTurnOnlyMode: data['isTurnOnlyMode'] == true,
    );
  }
}
