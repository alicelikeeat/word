import Foundation

/// 第一次打开时已有的几卷，都是早已进入公版的古文。每卷住在自己的宇宙里
enum Texts {
    private static func add(_ p: Paper, _ title: String, _ face: String, _ material: String, form: Form = .scroll, _ ps: [String]) {
        p.addStream(title: title, x: 0, y: 0, segs: [p.makeSeg(.title, title)] + ps.map { p.makeSeg(.print, $0) },
                    universe: Universe(face: face, material: material, form: form.rawValue))
    }
    private static func add(_ p: Paper, _ title: String, _ form: Form, _ ps: [String]) {
        p.addStream(title: title, x: 0, y: 0, segs: [p.makeSeg(.title, title)] + ps.map { p.makeSeg(.print, $0) }, universe: form.dress)
    }

    /// 旧版带来的那几篇，换上这一版给它们配的样子；别的卷子还是手卷
    static func dress(_ title: String, _ u: Universe?) -> Universe {
        for (t, form) in [("心经", Form.sutra), ("湖心亭看雪", .page), ("陋室铭", .page), ("雪夜访戴", .bound)] where title.hasPrefix(t) {
            return t == "陋室铭" ? Universe(face: "qiu", material: form.dress.material, form: form.rawValue) : form.dress
        }
        return u ?? Form.scroll.dress
    }

    /// 0.6 存下的卷子：还穿着当时配好的那一套，就换上新配的；自己挑过的不动
    static func renew(_ title: String, _ u: Universe?) -> Universe {
        guard var u else { return Form.scroll.dress }
        if u.form == nil { u.form = Form.scroll.rawValue }
        for (t, face, material, new) in [("墨梅", "longcang", "silk", "youran"), ("春江花月夜", "mashan", "lacquer-shell", "dongpo"), ("桃花源记", "mashan", "silk", "chun"),
                                         ("江雪", "mashan", "paper-old", "liujian"), ("陋室铭", "kai", "paper-new", "qiu")]
        where title.hasPrefix(t) && u.face == face && u.material == material { u.face = new; return u }
        return u == u.shape.worn ? u.shape.dress : u
    }

    static func first(_ p: Paper) {
        add(p, "记承天寺夜游 · 苏轼", .scroll, [
            "元丰六年十月十二日夜，解衣欲睡，月色入户，欣然起行。念无与为乐者，遂至承天寺寻张怀民。怀民亦未寝，相与步于中庭。",
            "庭下如积水空明，水中藻、荇交横，盖竹柏影也。何夜无月？何处无竹柏？但少闲人如吾两人者耳。"
        ])
    }

    static func sutra(_ p: Paper) {
        add(p, "心经 · 玄奘 译", .sutra, [
            "观自在菩萨，行深般若波罗蜜多时，照见五蕴皆空，度一切苦厄。舍利子，色不异空，空不异色，色即是空，空即是色，受想行识，亦复如是。舍利子，是诸法空相，不生不灭，不垢不净，不增不减。是故空中无色，无受想行识，无眼耳鼻舌身意，无色声香味触法，无眼界，乃至无意识界。无无明，亦无无明尽，乃至无老死，亦无老死尽。无苦集灭道，无智亦无得。",
            "以无所得故，菩提萨埵，依般若波罗蜜多故，心无挂碍。无挂碍故，无有恐怖，远离颠倒梦想，究竟涅槃。三世诸佛，依般若波罗蜜多故，得阿耨多罗三藐三菩提。故知般若波罗蜜多，是大神咒，是大明咒，是无上咒，是无等等咒，能除一切苦，真实不虚。故说般若波罗蜜多咒，即说咒曰：揭谛揭谛，波罗揭谛，波罗僧揭谛，菩提萨婆诃。"
        ])
    }

    static func fill(_ p: Paper) {
        first(p)
        sutra(p)
        add(p, "湖心亭看雪 · 张岱", .page, [
            "崇祯五年十二月，余住西湖。大雪三日，湖中人鸟声俱绝。是日更定矣，余拏一小舟，拥毳衣炉火，独往湖心亭看雪。雾凇沆砀，天与云与山与水，上下一白。湖上影子，惟长堤一痕、湖心亭一点、与余舟一芥、舟中人两三粒而已。",
            "到亭上，有两人铺毡对坐，一童子烧酒炉正沸。见余大喜曰：「湖中焉得更有此人！」拉余同饮。余强饮三大白而别。问其姓氏，是金陵人，客此。及下船，舟子喃喃曰：「莫说相公痴，更有痴似相公者！」"
        ])
        add(p, "雪夜访戴 · 世说新语", .bound, [
            "王子猷居山阴，夜大雪，眠觉，开室，命酌酒。四望皎然，因起彷徨，咏左思《招隐》诗。忽忆戴安道，时戴在剡，即便夜乘小船就之。经宿方至，造门不前而返。人问其故，王曰：「吾本乘兴而行，兴尽而返，何必见戴？」"
        ])
        add(p, "墨梅 · 王冕", "youran", "silk", ["吾家洗砚池头树，\n个个花开淡墨痕。\n不要人夸好颜色，\n只流清气满乾坤。"])
        add(p, "春江花月夜 · 张若虚", "dongpo", "lacquer-shell", [
            "春江潮水连海平，海上明月共潮生。\n滟滟随波千万里，何处春江无月明。\n江流宛转绕芳甸，月照花林皆似霰。\n空里流霜不觉飞，汀上白沙看不见。"
        ])
        add(p, "桃花源记 · 陶渊明", "chun", "silk", [
            "晋太元中，武陵人捕鱼为业。缘溪行，忘路之远近。忽逢桃花林，夹岸数百步，中无杂树，芳草鲜美，落英缤纷。渔人甚异之，复前行，欲穷其林。",
            "林尽水源，便得一山，山有小口，仿佛若有光。便舍船，从口入。初极狭，才通人。复行数十步，豁然开朗。土地平旷，屋舍俨然，有良田美池桑竹之属。阡陌交通，鸡犬相闻。"
        ])
        add(p, "陋室铭 · 刘禹锡", "qiu", "paper-new", form: .page, [
            "山不在高，有仙则名。水不在深，有龙则灵。斯是陋室，惟吾德馨。苔痕上阶绿，草色入帘青。谈笑有鸿儒，往来无白丁。可以调素琴，阅金经。无丝竹之乱耳，无案牍之劳形。南阳诸葛庐，西蜀子云亭。孔子云：何陋之有？"
        ])
        add(p, "江雪 · 柳宗元", "liujian", "paper-old", ["千山鸟飞绝，\n万径人踪灭。\n孤舟蓑笠翁，\n独钓寒江雪。"])
    }
}
