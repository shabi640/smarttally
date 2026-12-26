//
//  ScreenshotTextScrubber+Labels.swift
//  finance · v7 · 抹信息的「标签表」：号码前面写着账号 / 分行号 / 税号 / 身份号这类字的，不管几位都抹
//  （所有者 2026-12-07 答题 500「加，按标签抹」，RULINGS 第 201 条；表按九种语言列，方案 §2.3a 第 1 条末尾那串是最低要求）
//
//  写法（每一条是一个**正则碎片**，大小写不分）：
//   · 条目里的空格 = 「可有可无的一个空白」（普通 / 不间断 / 窄不间断空格都认），条目里的 `.` = 「可有可无的一个点」；
//     所以 `acc. no.` 同时认 `Acc no`、`Acc. No.`、`ACCNO`。
//   · 条目里可以直接写字符类，处理重音和写法差异：`n[uú]mero`、`n[º°o]`、`d['’]identit[eé]`。
//     ICU 的大小写不分不会替你抹掉重音，所以带重音的字母两种写法都要列进类里。
//   · 拉丁字母的条目前后各有一道边界（前面不能紧挨字母 / 数字，后面不能紧挨字母）：`nif` 不会中 `unifor`，`cf` 不会中 `Cfr`。
//     中文条目没有空格分词，不加边界。
//   · 按条目长度从长到短排进一个「或」里，免得 `conto` 抢在 `conto corrente` 前面把后半截留成「不是号码」。
//   · ⛔ 不放裸的 `VAT` / `BTW` / `IVA` / `TAX`：那是税额行的标签（`VAT 20%⇥1.67`），后面跟的是真金额。
//     税号只认带「号」字的写法（`VAT No.`、`BTW-nummer`、`Partita IVA`、`P.IVA`）。
//   · 改表要同步 `labels.md`（交代里另存的那份）和 `ScreenshotTextScrubberLabelTests` 里每种语言的一正一反。
//
//  怎么认「标签后面的号码」见 `ScreenshotTextScrubber.parseLabeledToken`；四种摆法（同一行紧跟 / 隔一个 TAB / 标签单独一行、号码在下一行 /
//  一行全是标签、下一行按 TAB 对着是值）见 `ScreenshotTextScrubber.scrub`、`labelOnlyLineSpans` 与 `labelColumnHits`。
//
//  单独的「账户」词就是「账号」（审查 P0-2，总控定）。九种语言逐个过了一遍（`账户` 等于「已有」）：
//    英 `account` / `acct.` / `acc.`（新）· 法 `compte`（新）· 西 `cuenta`（新）· 荷 `rekening`（新）· 意 `conto`（已有）· 德 `konto`（已有）·
//    葡 `conta`（已有）· 波 `konto` / `rachunek`（已有）· 中 `账户` / `帐户` / `賬戶` / `帳戶`（已有）。
//  位数门槛不变（至少 5 个字母数字、其中至少 4 个数字，`parseLabeledToken`；这是在等所有者答的题 545）：所以 `Account 2026`、`Account balance` 不抹。
//

import Foundation

/// 标签表本体（只放字，不放逻辑）。
enum ScrubLabels {

    /// 中文（简体 + 繁体）
    static let zh: [String] = [
        "银行账号", "银行帐号", "银行卡号", "收款账号", "收款帐号", "付款账号", "付款帐号", "转入账号", "转出账号", "账号", "帐号", "账户", "帐户",
        "卡号", "身份证号码", "身份证号", "身份证", "证件号码", "证件号", "证件编号", "纳税人识别号", "纳税识别号", "税号", "统一社会信用代码", "社会信用代码",
        "护照号码", "护照号", "会员卡号", "会员号", "客户号", "客户编号", "銀行賬號", "銀行帳號", "銀行卡號", "收款賬號", "收款帳號", "賬號", "帳號",
        "賬戶", "帳戶", "卡號", "身份證號碼", "身份證號", "身份證", "證件號碼", "證件號", "納稅人識別號", "稅號", "統一社會信用代碼", "護照號碼", "護照號",
        "會員卡號", "會員號", "客戶號",
    ]

    /// 台港日补充（身分證 / 統一編號 / 居留證 / 日文证件、账号、会员、保险）。中日文条目不加边界。
    static let cjkExtra: [String] = [
        "身分證字號", "身份證字號", "身份证字号", "身分證號碼", "身分證號", "身分證", "統一編號", "统一编号", "居留證號碼", "居留證號", "居留證", "居留证号", "居留证",
        "護照號碼", "駕照號碼", "駕照", "驾照号码", "驾照号", "驾照", "驾驶证号码", "驾驶证号", "驾驶证", "駕駛執照", "社保卡号", "社保号码", "社保号",
        "社会保障号", "医保卡号", "医保号", "健保卡號", "健保卡號碼", "納稅人編號", "纳税人编号", "台胞證", "台胞证号", "港澳通行證", "回乡证号",
        "マイナンバー", "個人番号", "口座番号", "口座", "会員番号", "会員ID", "免許証番号", "運転免許証番号", "運転免許証", "免許証", "パスポート番号", "旅券番号",
        "保険証番号", "被保険者番号", "保険者番号", "基礎年金番号", "年金番号", "お客様番号", "顧客番号", "契約番号", "カード番号", "クレジットカード番号",
        "在留カード番号", "在留カード", "法人番号", "登録番号",
        "買方統編", "賣方統編", "統編", "统编", "健保卡", "病歷號碼", "病歷號", "病历号", "就诊卡号", "保険証", "記号・番号", "記号番号", "診療券番号", "患者番号",
    ]

    /// 英语
    static let en: [String] = [
        "account", "acct.", "acc.",
        "account number", "account no.", "account num.", "account nr.", "account #", "acct. number",
        "acct. no.", "acct #", "acc. number", "acc. no.", "acc. num.", "acc #", "a/c number", "a/c no.",
        "a/c", "bank account number", "bank account no.", "bank account", "bank acct", "sort code",
        "sortcode", "bsb", "routing number", "routing no.", "routing #", "routing", "aba", "iban",
        "card number", "card no.", "card #", "credit card number", "member number", "member no.",
        "member id", "membership number", "membership no.", "customer number", "customer no.",
        "fund number", "fund no.", "health fund number", "health fund no.", "patient number", "patient no.", "patient id",
        "customer id", "tax id", "tax number", "tax no.", "tax reg.", "tax registration number",
        "vat number", "vat no.", "vat reg. no.", "vat reg.", "vat registration", "vat id", "ein", "ssn",
        "tin", "national insurance number", "national insurance no.", "ni number", "ni no.",
        "passport number", "passport no.", "passport", "id number", "id no.", "id card",
        "driver['’]?s licen[cs]e number", "driving licen[cs]e number", "licen[cs]e number",
        "company number", "company no.", "company reg.", "registration number", "registration no.",
        "reg. no.",
        // 证件 / 税号 / 社保 / 医保 / 驾照（英 / 爱 / 澳新 / 新加坡 / 阿联酋 / 美加）
        "nhs number", "nhs no.", "nhs", "utr", "unique taxpayer reference", "national insurance", "nino",
        "pps number", "pps no.", "ppsn", "pps", "tfn", "tax file number", "medicare number", "medicare no.", "medicare card",
        "medicare", "ird number", "ird no.", "ird", "driver licen[cs]e", "driver['’]?s licen[cs]e", "driving licen[cs]e",
        "licen[cs]e no.", "dl number", "dl no.", "dl #", "nric no.", "nric", "fin", "uen", "emirates id number", "emirates id",
        "social security number", "social security no.", "social security", "sin", "social insurance number", "itin",
        "health insurance number", "health card number", "insurance number", "policy number", "policy no.",
        "national id number", "national id", "identity number", "identity card number", "identity card", "id card number",
        "passport id", "state id", "mbi",
    ]

    /// 德语
    static let de: [String] = [
        "kontonummer", "konto-nummer", "konto-nr.", "konto nr.", "kontonr.", "konto", "kto.-nr.",
        "kto. nr.", "kto.", "bankleitzahl", "blz", "iban", "steuernummer", "steuer-nr.", "steuer nr.",
        "steuer-id", "steuer id", "steuer-identifikationsnummer", "steueridentifikationsnummer", "st.-nr.",
        "st. nr.", "ust-idnr.", "ust-id-nr.", "ust-id", "ust id", "umsatzsteuer-identifikationsnummer",
        "umsatzsteuer-id", "umsatzsteuer id", "kundennummer", "kunden-nr.", "kunden nr.", "kundennr.",
        "mitgliedsnummer", "mitglieds-nr.", "mitgliedsnr.", "kreditkartennummer", "kartennummer",
        "karten-nr.", "personalausweisnummer", "personalausweis-nr.", "ausweisnummer", "ausweis-nr.",
        "sozialversicherungsnummer", "versicherungsnummer",
        "versichertennummer", "versicherten-nr.", "versichertennr.", "krankenversichertennummer", "krankenversicherungsnummer",
        "steuerliche identifikationsnummer", "identifikationsnummer", "steuer-idnr.", "idnr.", "personalausweis", "reisepassnummer",
        "reisepass", "f[uü]hrerscheinnummer", "f[uü]hrerschein", "sv-nummer", "svnr.", "sozialversicherungsnr.",
        "uid-nummer", "versicherungsnr.", "pass-nr.", "passnummer",
    ]

    /// 法语
    static let fr: [String] = [
        "compte", "n[º°o]. de compte", "n[º°o]. compte", "num[eé]ro de compte", "compte bancaire", "rib", "iban",
        "code banque", "code guichet", "code agence", "siren", "siret", "num[eé]ro fiscal",
        "n[º°o]. fiscal", "num[eé]ro de tva", "n[º°o]. de tva", "n[º°o]. tva", "tva intracommunautaire",
        "num[eé]ro de carte", "n[º°o]. de carte", "carte n[º°o].", "n[º°o]. de client", "n[º°o]. client",
        "num[eé]ro de client", "num[eé]ro client", "carte d['’]identit[eé]",
        "carte nationale d['’]identit[eé]", "cni", "num[eé]ro de s[eé]curit[eé] sociale",
        "n[º°o]. de s[eé]curit[eé] sociale", "num[eé]ro de passeport", "passeport",
        "nir", "n[º°o]. nir", "num[eé]ro nir", "num[eé]ro d['’]identification fiscale", "n[º°o]. s[eé]cu", "num[eé]ro de s[eé]cu",
        "s[eé]curit[eé] sociale", "carte vitale", "num[eé]ro de carte vitale", "num[eé]ro de permis", "n[º°o]. de permis",
        "permis de conduire", "num[eé]ro d['’]allocataire", "n[º°o]. d['’]allocataire", "titre de s[eé]jour", "spi",
    ]

    /// 意大利语
    static let it: [String] = [
        "codice fiscale", "cod. fiscale", "c.f.", "cf", "partita iva", "p. iva", "p.iva", "piva",
        "conto corrente", "conto", "c/c", "n. conto", "numero di conto", "numero conto", "numero di carta",
        "numero carta", "carta n.", "numero cliente", "n. cliente", "numero di cliente",
        "tessera sanitaria", "n. tessera", "numero tessera", "tessera", "carta d['’]identit[àa]", "iban",
        "numero di codice fiscale", "n. patente", "numero patente", "numero di patente", "patente", "passaporto",
        "numero di passaporto", "codice cliente", "codice socio", "codice utente",
    ]

    /// 西班牙语
    static let es: [String] = [
        "cuenta", "nif", "nie", "dni", "cif", "n[uú]mero de cuenta", "n[º°o]. de cuenta", "cuenta bancaria",
        "cuenta corriente", "ccc", "n[uú]mero de tarjeta", "n[º°o]. de tarjeta", "n[º°o]. tarjeta",
        "tarjeta n[º°o].", "n[uú]mero de socio", "n[º°o]. de socio", "n[º°o]. socio",
        "n[uú]mero de cliente", "n[º°o]. de cliente", "n[º°o]. cliente", "pasaporte",
        "documento de identidad", "c[eé]dula", "rfc", "curp", "iban",
        "seguridad social", "n[uú]mero de la seguridad social", "n[uú]mero de seguridad social", "n[uú]mero de afiliaci[oó]n",
        "afiliaci[oó]n", "nuss", "permiso de conducir", "carnet de conducir", "n[uú]mero de pasaporte", "tarjeta sanitaria",
        "n[uú]mero de la tarjeta sanitaria",
    ]

    /// 葡萄牙语
    static let pt: [String] = [
        "nif", "nipc", "niss", "nib", "n[º°o]. contribuinte", "contribuinte", "cpf", "cnpj", "rg",
        "conta banc[aá]ria", "conta corrente", "conta", "n[uú]mero da conta", "n[º°o]. da conta",
        "ag[eê]ncia", "n[uú]mero do cart[aã]o", "n[º°o]. do cart[aã]o", "cart[aã]o de cidad[aã]o",
        "cart[aã]o", "bilhete de identidade", "n[º°o]. de cliente", "n[uú]mero de cliente", "passaporte",
        "iban",
        "cc", "n[º°o]. de identifica[cç][aã]o fiscal", "n[uú]mero de identifica[cç][aã]o fiscal", "n[uú]mero de utente", "utente",
        "carta de condu[cç][aã]o", "n[uú]mero de identifica[cç][aã]o civil", "cnh", "cns", "pis", "nis", "n[uú]mero do cpf",
        "t[ií]tulo de eleitor",
    ]

    /// 荷兰语
    static let nl: [String] = [
        "rekening", "rekeningnummer", "rekening nr.", "rekening-nr.", "rekeningnr.", "iban", "bsn",
        "burgerservicenummer", "btw-nummer", "btw nummer", "btw-nr.", "btw nr.", "btw-id", "kvk-nummer",
        "kvk nummer", "kvk", "klantnummer", "klant nr.", "klantnr.", "pasnummer", "kaartnummer",
        "creditcardnummer", "paspoortnummer", "id-nummer", "identiteitskaart",
        "rijbewijsnummer", "rijbewijs", "paspoort", "polisnummer", "relatienummer", "sofinummer", "a-nummer", "vreemdelingennummer",
        "bsn-nummer", "burgerservicenr.",
    ]

    /// 波兰语
    static let pl: [String] = [
        "pesel", "nip", "regon", "krs", "nr konta", "nr. konta", "numer konta", "nr rachunku",
        "nr. rachunku", "numer rachunku", "rachunek bankowy", "rachunek", "konto", "numer karty",
        "nr karty", "nr. karty", "numer dowodu", "nr dowodu", "nr. dowodu", "dow[oó]d osobisty",
        "dow[oó]d", "paszport", "numer paszportu", "numer klienta", "nr klienta", "nr. klienta",
        "numer pesel", "nr pesel", "numer nip", "nr nip", "numer ewidencyjny", "prawo jazdy", "numer prawa jazdy", "nr prawa jazdy",
        "numer ubezpieczenia", "nr ubezpieczenia", "numer polisy", "nr polisy",
    ]

    /// 北欧（瑞典 / 丹麦 / 挪威 / 芬兰 / 冰岛）
    static let nordic: [String] = [
        "personnummer", "personnr.", "samordningsnummer", "cpr", "cpr-nummer", "cpr-nr.", "cpr nr.", "f[øo]dselsnummer",
        "f[øo]dselsnr.", "henkil[öo]tunnus", "hetu", "kennitala", "sosiaaliturvatunnus", "organisationsnummer",
        "organisasjonsnummer", "cvr-nummer", "cvr-nr.", "cvr", "kontonr.", "kundnummer", "kundenummer", "kundenr.",
        "medlemsnummer", "passnummer", "k[oö]rkortsnummer", "f[oø]rerkortnummer", "f[oø]rerkort",
    ]

    /// 电话标签（方案之外加的兜底，见 `ScreenshotTextScrubber` 文件头）：拉丁字母写法。
    ///
    /// 出处：下面每一组都是写手凭记忆列的小票 / 付款页 / 信头 / 邮件签名上常见的电话写法，**没联网核，没拿真小票量过**；
    /// 漏的写法后果只是这个标签后面的号码要靠系统识别（和 `+` 开头的兜底）。条目写法见文件头（空格 = 可有可无的空白、`.` = 可有可无的点）。
    ///  · 各语言通用的 `Tel` 族：`t[eé]l`（法文 `Tél.`、其余语言 `Tel.`；德 / 意 / 西 / 葡 / 荷 / 波都用 `Tel.`）和各语言的全称
    ///    （`telephone` / `téléphone` / `telefon` / `telefone` / `telefono` / `teléfono` / `telefoon`）。
    ///  · 英：`Ph` / `Ph.`、`Mob` / `Mobile` / `Cell` 和它们的 `… no.` / `… number` 写法；
    ///    `phone number` 一类的老条目照旧。单字母的 `T:` `P:` `M:` 不在这里，见 `phoneSingleLetters`。
    ///  · 德：`Fon`、`Funk`、`Handy` / `Mobil`、`Rufnummer`、`Telefonnr.` / `Tel.-Nr.` / `Telnr.`、`Handynummer` / `Mobilnummer`。
    ///  · 法：`Portable`、`Port.`、`Mobile`、`Fixe`、`N° de téléphone` / `N° de tél.`。
    ///  · 意：`Cell.` / `Cellulare`、`Numero di telefono`（`Tel/Cell` 靠 `Cell` 认）。
    ///  · 西：`Tfno.`、`Tlf.`、`Tlfno.`、`Telf.`、`Móvil`、`Celular` / `Cel.`、`Número de teléfono`。
    ///  · 葡：`Tlm.`（telemóvel）、`Tlf.`、`Telef.`、`Telemóvel`、`Celular` / `Cel.`、`Número de telefone`。
    ///  · 荷：`Tel.`、`Telefoon`、`Mobiel` / `Mob.`、`GSM`、`Telnr.`、`Telefoonnummer`、`Mobiel nummer`。
    ///  · 波：`Tel.`、`Telefon`、`Kom.` / `Komórka` / `Telefon komórkowy`（手机）、`Tel. kontaktowy`、`Numer telefonu` / `Nr telefonu`。
    ///  · `Fax` 也收：传真号码也是电话号码。
    static let phoneLatin: [String] = [
        "t[eé]l", "telephone", "t[eé]l[eé]phone", "telefon", "telefone", "telefono", "tel[eé]fono",
        "telem[oó]vel", "telefoon", "phone", "mobile", "mob", "cell", "handy", "mobil", "gsm", "portable",
        "cellulare", "m[oó]vil", "celular", "mobiel", "fax", "contact number", "phone number", "phone no.",
        "tel. no.", "telefonnummer", "num[eé]ro de t[eé]l[eé]phone", "numer telefonu", "nr telefonu",
        // 补（P0-1 / P0-5）：
        "ph", "tfno", "tfn", "tlf", "tlfn", "tlfno", "telf", "telef", "tlm", "cel",
        "telephone number", "telephone no.", "tel. number", "mobile number", "mobile no.", "mobile phone",
        "mob. no.", "cell phone", "cell no.",
        "fon", "funk", "mobiltelefon", "rufnummer", "telefonnr.", "telefon-nr.", "tel.-nr.", "telnr.",
        "handynummer", "mobilnummer",
        "port.", "fixe", "n[º°o]. de t[eé]l[eé]phone", "n[º°o]. de t[eé]l", "n[º°o]. t[eé]l",
        "numero di telefono", "n[uú]mero de tel[eé]fono", "n[uú]mero de telefone", "n[uú]mero de telem[oó]vel",
        "telefoonnummer", "mobiel nummer", "mobiel nr.",
        "kom.", "kom[oó]rka", "telefon kom[oó]rkowy", "tel. kontaktowy", "telefon kontaktowy",
        // 聊天软件后面写的就是手机号（新加坡、香港的号码只有 8 位，靠这个认）
        "whatsapp", "viber", "telegram", "signal",
    ]

    /// 单个字母的电话标签（`T: 020 …`、`P: …`、`M: …`、`F: …`、`C: …`、`H: …`、`W: …`）：信头、邮件签名、美式小票上常见的写法
    /// （写手凭记忆列的，没联网核）。**后面必须紧跟冒号**（半角 / 全角，冒号前可隔空格），否则 `T 4`、`P 12`、`Pt 2` 这类会被误当标签；
    /// 号码照旧要 7–17 位数字。
    static let phoneSingleLetters: [String] = ["t", "p", "m", "f", "c", "h", "w"]

    /// 电话标签：中文
    static let phoneCJK: [String] = [
        "电话号码", "电话", "電話號碼", "電話", "手机号码", "手机号", "手机", "手機號碼", "手機", "联系电话", "聯絡電話", "聯繫電話", "联系方式",
        "收货电话", "收件人电话", "客服电话",
        "微信号", "微信",
    ]

    /// 所有「号码标签」，拉丁字母写法。
    static var numberLatin: [String] {
        [en, de, fr, it, es, pt, nl, pl, nordic].flatMap { (table: [String]) -> [String] in table }
    }

    /// 所有「号码标签」，中文写法。
    static var numberCJK: [String] { zh + cjkExtra }
}

/// 编好的几条正则（一次 `scrub` 编一回；编不出来 = 对应那一类标签不认，但不影响别的）。
struct ScrubLabelRegexes {
    /// 在一行里找「号码标签」。
    let numberSearch: NSRegularExpression?
    /// 整行就是一个号码标签（后面只许跟冒号、点、空白）：标签单独一行、号码在下一行的那种摆法。
    let numberLineOnly: NSRegularExpression?
    /// 在一行里找「电话标签」。
    let phoneSearch: NSRegularExpression?
    /// 整行就是一个电话标签（后面只许跟冒号、点、空白）：标签单独一行、电话在下一行的那种摆法。
    let phoneLineOnly: NSRegularExpression?
    /// 号码前面可有的「N° / Nr. / No. / Num.」。
    let numberPrefix: NSRegularExpression?

    static func make() -> ScrubLabelRegexes {
        let number = alternation(latin: ScrubLabels.numberLatin, cjk: ScrubLabels.numberCJK)
        let gap = #"[ \t\u00A0\u202F]"#
        // 电话标签 = 上面的表 + 单字母（后面紧跟冒号才算：用前瞻，命中的范围只是那个字母，冒号留给后面「跳过标签后的冒号」那一步）。
        let singleLetter = [#"(?<![\p{L}\p{N}])["#, ScrubLabels.phoneSingleLetters.joined(), #"](?="#, gap, #"*[:\uFF1A])"#].joined()
        let phone = [alternation(latin: ScrubLabels.phoneLatin, cjk: ScrubLabels.phoneCJK), singleLetter].joined(separator: "|")
        let lineOnly = ["^", gap, "*(?:", number, ")", gap, #"*[:\uFF1A.#=]*"#, gap, "*$"].joined()
        let phoneLineOnly = ["^", gap, "*(?:", phone, ")", gap, #"*[:\uFF1A.#=]*"#, gap, "*$"].joined()
        let prefix = #"(?:n[\u00BA\u00B0o]\.?|nr\.?|no\.?|num\.?|n\.)[ \t\u00A0\u202F:#]*(?=[A-Za-z0-9])"#
        return ScrubLabelRegexes(
            numberSearch: try? NSRegularExpression(pattern: number, options: [.caseInsensitive]),
            numberLineOnly: try? NSRegularExpression(pattern: lineOnly, options: [.caseInsensitive]),
            phoneSearch: try? NSRegularExpression(pattern: phone, options: [.caseInsensitive]),
            phoneLineOnly: try? NSRegularExpression(pattern: phoneLineOnly, options: [.caseInsensitive]),
            numberPrefix: try? NSRegularExpression(pattern: prefix, options: [.caseInsensitive]))
    }

    /// 条目 → 正则碎片：空格变「可有可无的一个空白」，点变「可有可无的一个点」，别的原样（所以条目里能直接写字符类）。
    static func fragment(_ entry: String) -> String {
        var out = ""
        for ch in entry {
            if ch == " " {
                out += #"[ \u00A0\u202F]?"#
            } else if ch == "." {
                out += #"\.?"#
            } else {
                out.append(ch)
            }
        }
        return out
    }

    /// 拉丁条目（带边界）+ 中文条目（不带边界）拼成一个「或」。
    static func alternation(latin: [String], cjk: [String]) -> String {
        let latinSorted = latin.sorted { $0.count > $1.count }
        let cjkSorted = cjk.sorted { $0.count > $1.count }
        var parts: [String] = []
        if !latinSorted.isEmpty {
            let body = latinSorted.map { fragment($0) }.joined(separator: "|")
            parts.append(#"(?<![\p{L}\p{N}])(?:"# + body + #")(?![\p{L}])"#)
        }
        if !cjkSorted.isEmpty {
            let body = cjkSorted.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
            parts.append("(?:" + body + ")")
        }
        return parts.joined(separator: "|")
    }
}
