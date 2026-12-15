import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_tv_app/app/constant.dart';
import 'package:simple_live_tv_app/app/app_focus_node.dart';
import 'package:simple_live_tv_app/services/local_storage_service.dart';

class Sites {
  static final Map<String, Site> allSites = {
    Constant.kBiliBili: Site(
      id: Constant.kBiliBili,
      logo: "assets/images/bilibili_2.png",
      name: "哔哩哔哩",
      liveSite: BiliBiliSite(),
      index: 0,
    ),
    Constant.kDouyu: Site(
      id: Constant.kDouyu,
      logo: "assets/images/douyu.png",
      name: "斗鱼直播",
      liveSite: DouyuSite(),
      index: 1,
    ),
    Constant.kHuya: Site(
      id: Constant.kHuya,
      logo: "assets/images/huya.png",
      name: "虎牙直播",
      liveSite: HuyaSite(),
      index: 2,
    ),
    Constant.kDouyin: Site(
      id: Constant.kDouyin,
      logo: "assets/images/douyin.png",
      name: "抖音直播",
      liveSite: DouyinSite(),
      index: 3,
    ),
    Constant.kKuaishou: Site(
      id: Constant.kKuaishou,
      logo: "assets/images/kuaishou.png",
      name: "快手直播",
      liveSite: KuaishouSite(
        categorySnapshotStore: const _CategorySnapshotStore(
          LocalStorageService.kKuaishouCategorySnapshot,
        ),
      ),
      index: 4,
    ),
    Constant.kXiaohongshu: Site(
      id: Constant.kXiaohongshu,
      logo: "assets/images/xiaohongshu.png",
      name: "小红书直播",
      liveSite: XiaohongshuSite(
        categorySnapshotStore: const _CategorySnapshotStore(
          LocalStorageService.kXiaohongshuCategorySnapshot,
        ),
      ),
      index: 5,
    ),
  };

  static void rememberCategoryImages(Site source, List<LiveCategory> items) {
    final target = allSites[Constant.kXiaohongshu]?.liveSite;
    if (source.id != Constant.kXiaohongshu && target is XiaohongshuSite) {
      target.rememberCategoryImages(source.id, items);
    }
  }

  static List<Site> get supportSites {
    return allSites.values.toList();
  }
}

class _CategorySnapshotStore implements CategorySnapshotStore {
  const _CategorySnapshotStore(this.key);
  final String key;

  @override
  Future<Map<String, dynamic>?> read() async {
    final value = LocalStorageService.instance.getValue<dynamic>(
      key,
      null,
    );
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  @override
  Future<void> write(Map<String, dynamic> snapshot) async {
    await LocalStorageService.instance.setValue(
      key,
      snapshot,
    );
  }
}

class Site {
  final String id;
  final String name;
  final String logo;
  final LiveSite liveSite;
  final int index;
  AppFocusNode appFocusNode = AppFocusNode();
  Site({
    required this.id,
    required this.liveSite,
    required this.logo,
    required this.name,
    required this.index,
  });
}
