import Foundation

/// Local SF Symbols for Douyin and Xiaohongshu category tiles.
enum LocalCategoryIcon {
    static func symbol(for name: String) -> String {
        let title = name.lowercased()
        func matches(_ words: String...) -> Bool {
            words.contains { title.contains($0) }
        }
        if matches("射击", "枪战", "战术竞技", "大逃杀", "绝地求生", "无畏契约", "反恐精英",
                   "pubg", "csgo", "cs:go", "cs2", "valorant", "apex") { return "scope" }
        if matches("竞技游戏", "对战", "moba", "英雄联盟", "王者荣耀", "lol", "dota", "刀塔") { return "trophy" }
        if matches("单机", "主机游戏") { return "display" }
        if matches("策略", "卡牌", "炉石") { return "rectangle.stack" }
        if matches("棋牌", "麻将", "斗地主") { return "suit.spade" }
        if matches("休闲", "益智") { return "puzzlepiece" }
        if matches("角色扮演", "rpg") { return "person" }
        if matches("游戏", "电竞", "手游", "网游") { return "gamecontroller" }
        if matches("唱", "音乐", "电台") { return "music.note" }
        if matches("舞") { return "figure.dance" }
        if matches("颜值", "才艺") { return "sparkles" }
        if matches("聊天", "交友", "情感") { return "bubble.left.and.bubble.right" }
        if matches("美食", "吃") { return "fork.knife" }
        if matches("兴趣", "手工", "绘画") { return "paintpalette" }
        if matches("运动", "体育", "健身") { return "figure.run" }
        if matches("户外", "旅行", "生活") { return "leaf" }
        if matches("车") { return "car" }
        if matches("文化") { return "book" }
        if matches("知识", "教育", "课堂") { return "graduationcap" }
        if matches("二次元", "动漫") { return "face.smiling" }
        if matches("财经", "股票") { return "chart.line.uptrend.xyaxis" }
        if matches("科技", "数码") { return "cpu" }
        if matches("影视", "电影", "综艺") { return "film" }
        if matches("购物", "电商") { return "bag" }
        if matches("萌宠", "宠物") { return "pawprint" }
        return "square.grid.2x2"
    }
}
