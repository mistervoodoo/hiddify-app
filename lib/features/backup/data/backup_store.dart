import 'package:drift/drift.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/features/app_based_routing/model/per_app_proxy_mode.dart';
import 'package:hiddify/features/backup/model/backup_archive.dart';

/// The database side of a backup. Keeping it behind an interface lets the
/// restore transaction be tested with a store that fails on purpose, without
/// changing how the real app writes profiles.
abstract interface class BackupStore {
  Future<List<BackupProfile>> readProfiles();
  Future<List<BackupAppProxy>> readAppProxies();

  /// Replaces every profile and app-routing row in one transaction. The
  /// archive's ids are inserted as they are; this never calls
  /// `ProfileDao.insert`, which renames a duplicate, nor any repository method
  /// that regenerates a config or an id.
  Future<void> replaceAll({required List<BackupProfile> profiles, required List<BackupAppProxy> appProxies});
}

class DriftBackupStore implements BackupStore {
  DriftBackupStore(this._db);

  final Db _db;

  @override
  Future<List<BackupProfile>> readProfiles() async {
    final rows = await (_db.select(_db.profileEntries)..orderBy([(tbl) => OrderingTerm(expression: tbl.name)])).get();
    return [for (final row in rows) _profileFromRow(row)];
  }

  @override
  Future<List<BackupAppProxy>> readAppProxies() async {
    final rows = await (_db.select(
      _db.appProxyEntries,
    )..orderBy([(tbl) => OrderingTerm(expression: tbl.mode), (tbl) => OrderingTerm(expression: tbl.pkgName)])).get();
    return [for (final row in rows) BackupAppProxy(mode: row.mode.name, pkgName: row.pkgName, flags: row.flags)];
  }

  @override
  Future<void> replaceAll({required List<BackupProfile> profiles, required List<BackupAppProxy> appProxies}) async {
    await _db.transaction(() async {
      await _db.delete(_db.appProxyEntries).go();
      await _db.delete(_db.profileEntries).go();
      if (profiles.isNotEmpty || appProxies.isNotEmpty) {
        await _db.batch((batch) {
          if (profiles.isNotEmpty) {
            batch.insertAll(_db.profileEntries, [for (final profile in profiles) _companion(profile)]);
          }
          if (appProxies.isNotEmpty) {
            batch.insertAll(_db.appProxyEntries, [
              for (final proxy in appProxies)
                AppProxyEntriesCompanion.insert(
                  mode: AppProxyMode.values.byName(proxy.mode),
                  pkgName: proxy.pkgName,
                  flags: Value(proxy.flags),
                ),
            ]);
          }
        });
      }
    });
  }

  static BackupProfile _profileFromRow(ProfileEntry row) => BackupProfile(
    id: row.id,
    type: row.type,
    active: row.active,
    name: row.name,
    url: row.url,
    lastUpdate: row.lastUpdate,
    updateInterval: row.updateInterval,
    upload: row.upload,
    download: row.download,
    total: row.total,
    expire: row.expire,
    webPageUrl: row.webPageUrl,
    supportUrl: row.supportUrl,
    populatedHeaders: row.populatedHeaders,
    userOverride: row.userOverride,
    pinned: row.pinned,
    config: null,
  );

  static ProfileEntriesCompanion _companion(BackupProfile profile) => ProfileEntriesCompanion.insert(
    id: profile.id,
    type: profile.type,
    active: profile.active,
    name: profile.name,
    url: Value(profile.url),
    lastUpdate: profile.lastUpdate,
    updateInterval: Value(profile.updateInterval),
    upload: Value(profile.upload),
    download: Value(profile.download),
    total: Value(profile.total),
    expire: Value(profile.expire),
    webPageUrl: Value(profile.webPageUrl),
    supportUrl: Value(profile.supportUrl),
    populatedHeaders: Value(profile.populatedHeaders),
    userOverride: Value(profile.userOverride),
    pinned: Value(profile.pinned),
  );
}
