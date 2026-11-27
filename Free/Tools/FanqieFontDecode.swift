// FanqieFontDecode.swift —— 番茄小说字体混淆解码表。
// 从 GitHub WindXRan/fanqie-radar 的 scraper.py 原样移植（MIT License）。
// 原理：番茄榜单页 __INITIAL_STATE__ 里的书名、作者、在读数等文本，部分字符
// 被替换成 PUA 私有区码点（U+E3E8 起）；按“码点 - 58344”查本表还原，表外
// 字符原样保留。表长 372，2026-11-24 用真实榜单页验证：解码后书名/作者/
// 在读数全部可读。禁止手改本表。
import Foundation

/// 番茄字体混淆解码（码点 58344 起查表）。
enum FanqieFontDecode {
    /// 解码表起点码点（U+E3E8）。
    static let startCode: UInt32 = 58344
    /// 解码表（372 字，与 fanqie-radar scraper.py 的 _CHAR_SEQUENCE 一致）。
    static let table = "D在主特家军然表场4要只v和�6别还g现儿岁��此象月3出战工相o男直失世F都平文什VO将真T那当�会立些u是十张学气大爱两命全后东性通被1它乐接而感车山公了常以何可话先pi叫轻M士w着变尔快l个说少色里安花远7难师放t报认面道S�克地度I好机U民写把万同水新没书电吃像斯5为y白几日教看但第加候作上拉住有法r事应位利你声身国问马女他Y比父xAHNsX边美对所金活回意到z从j知又内因点Q三定8Rb正或夫向德听更�得告并本q过记L让打f人就者去原满体做经K走如孩cG给使物�最笑部�员等受k行一条果动光门头见往自解成处天能于名其发总母的死手入路进心来h时力多开已许d至由很界n小与Z想代么分生口再妈望次西风种带J�实情才这�E我神格长觉间年眼无不亲关结0友信下却重己老2音字m呢明之前高PB目太e9起稜她也W用方子英每理便四数期中C外样a海们任"
    /// 惰性转成码点数组，避免每次按下标取字时 O(n) 寻址。
    private static let tableScalars: [Unicode.Scalar] = Array(table.unicodeScalars)

    /// 解码一段可能含 PUA 混淆字符的文本；无混淆字符时原样返回。
    static func decode(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            let idx = Int(scalar.value) - Int(startCode)
            if idx >= 0 && idx < tableScalars.count {
                out.append(tableScalars[idx])
            } else {
                out.append(scalar)
            }
        }
        return String(String.UnicodeScalarView(out))
    }
}
