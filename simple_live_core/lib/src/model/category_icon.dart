/// Shared by the mobile, desktop and Android TV category grids.
enum LocalCategoryIcon {
  grid,
  game,
  shooter,
  battle,
  singlePlayer,
  strategy,
  chess,
  casual,
  rolePlaying,
  music,
  talent,
  dance,
  chat,
  food,
  life,
  craft,
  sports,
  car,
  education,
  anime,
  finance,
  tech,
  film,
  shopping,
  pets,
  culture;

  static LocalCategoryIcon forName(String name) {
    final title = name.trim().toLowerCase();
    bool matches(List<String> words) => words.any(title.contains);
    if (matches(const [
      '射击',
      '枪战',
      '战术竞技',
      '大逃杀',
      '绝地求生',
      '无畏契约',
      '反恐精英',
      'pubg',
      'csgo',
      'cs:go',
      'cs2',
      'valorant',
      'apex',
    ])) {
      return shooter;
    }
    if (matches(
        const ['竞技游戏', '对战', 'moba', '英雄联盟', '王者荣耀', 'lol', 'dota', '刀塔'])) {
      return battle;
    }
    if (matches(const ['单机', '主机游戏'])) return singlePlayer;
    if (matches(const ['策略', '卡牌', '炉石'])) return strategy;
    if (matches(const ['棋牌', '麻将', '斗地主'])) return chess;
    if (matches(const ['休闲', '益智'])) return casual;
    if (matches(const ['角色扮演', 'rpg'])) return rolePlaying;
    if (matches(const ['游戏', '电竞', '手游', '网游'])) return game;
    if (matches(const ['唱', '音乐', '电台'])) return music;
    if (title.contains('舞')) return dance;
    if (matches(const ['颜值', '才艺'])) return talent;
    if (matches(const ['聊天', '交友', '情感'])) return chat;
    if (matches(const ['美食', '吃'])) return food;
    if (matches(const ['兴趣', '手工', '绘画'])) return craft;
    if (matches(const ['运动', '体育', '健身'])) return sports;
    if (matches(const ['户外', '旅行', '生活'])) return life;
    if (title.contains('车')) return car;
    if (title.contains('文化')) return culture;
    if (matches(const ['知识', '教育', '课堂'])) return education;
    if (matches(const ['二次元', '动漫'])) return anime;
    if (matches(const ['财经', '股票'])) return finance;
    if (matches(const ['科技', '数码'])) return tech;
    if (matches(const ['影视', '电影', '综艺'])) return film;
    if (matches(const ['购物', '电商'])) return shopping;
    if (matches(const ['萌宠', '宠物'])) return pets;
    return grid;
  }
}
