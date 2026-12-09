import 'offline_media_store.dart';

OfflineMediaStore createPlatformOfflineMediaStore() =>
    InMemoryOfflineMediaStore();
