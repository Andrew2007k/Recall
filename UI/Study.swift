import SwiftUI

enum Rich {
    enum Piece { case text(AttributedString), image(String), sound(String) }
    static func parse(_ html: String, size: CGFloat, weight: Font.Weight) -> [Piece] {
        var out = [Piece](), value = AttributedString()
        var bold = false, italic = false, mark = false, underline = false, small = false
        var pending = false, ordered = 0
        func flush() {
            if !value.characters.isEmpty { out.append(.text(value)) }
            value = AttributedString(); pending = false
        }
        func append(_ raw: String) {
            if raw.isEmpty { return }
            var s = raw.replacing("(?m)^\\s+$"," ").decoded
            if pending { s = String(s.drop(while: { $0.isWhitespace })); if s.isEmpty { return } }
            if pending && !value.characters.isEmpty { s = "\n" + s }
            pending = false
            var a = AttributedString(s)
            let font = Font.system(size:small ? size*0.78 : size,weight:bold || mark ? .bold : weight)
            a.font = italic ? font.italic() : font
            if mark { a.foregroundColor = Palette.teal }
            if underline { a.underlineStyle = .single }
            value.append(a)
        }
        let input = html.sanitized.clean
        let ns = input as NSString
        let pattern = try! NSRegularExpression(pattern:#"(?is)</?[a-z][^>]*>|\[sound:[^\]]+\]"#)
        var offset = 0
        for match in pattern.matches(in:input,range:NSRange(location:0,length:ns.length)) {
            append(ns.substring(with:NSRange(location:offset,length:match.range.location-offset)))
            offset = NSMaxRange(match.range)
            let token = ns.substring(with:match.range)
            if token.hasPrefix("[") { flush(); out.append(.sound(String(token.dropFirst(7).dropLast()))); continue }
            let key = token.dropFirst().dropLast().lowercased().split(whereSeparator:{ $0.isWhitespace }).first.map(String.init) ?? ""
            switch key {
            case "strong","b": bold = true
            case "/strong","/b": bold = false
            case "i","em": italic = true
            case "/i","/em": italic = false
            case "mark": mark = true
            case "/mark": mark = false
            case "u": underline = true
            case "/u": underline = false
            case "small","sup","sub": small = true
            case "/small","/sup","/sub": small = false
            case "br","br/","hr","p","div","/p","/div","/li","/tr","/ul": pending = true
            case "ol": ordered = 1
            case "/ol": ordered = 0; pending = true
            case "li":
                pending = true; append(ordered > 0 ? "\(ordered). " : "• ")
                if ordered > 0 { ordered += 1 }
            case "/td": append("   ")
            case "img","audio":
                if let name = token.matches(#"(?i)\bsrc\s*=\s*["']?([^"'\s>]+)"#).first?[1] {
                    flush(); out.append(key == "img" ? .image(name) : .sound(name))
                }
            default: break
            }
        }
        append(ns.substring(from:offset)); flush()
        return out
    }
}
struct CardText: View {
    let m: Workspace
    let html: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    @State var zoom: NSImage?
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            ForEach(Array(Rich.parse(html,size:size,weight:weight).enumerated()),id:\.offset) { _,piece in
                switch piece {
                case .text(let a):
                    Text(a).lineSpacing(size*0.26).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                case .image(let name):
                    if let path = m.storage.mediaURL(name), let image = NSImage(contentsOf:path) {
                        Button { zoom = image } label: {
                            Image(nsImage:image).resizable().scaledToFit().frame(maxWidth:min(680,image.size.width),maxHeight:340).clipShape(RoundedRectangle(cornerRadius:9))
                        }.buttonStyle(.plain).help("Enlarge image")
                    } else { Label("Image unavailable",systemImage:"photo").foregroundStyle(Palette.muted) }
                case .sound(let name):
                    if let path = m.storage.mediaURL(name) {
                        Button { m.play(path) } label: { Label("Play audio",systemImage:"speaker.wave.2") }.buttonStyle(Pill(compact:true))
                    } else { Label("Audio unavailable",systemImage:"speaker.slash") }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
            .sheet(isPresented:Binding(get:{ zoom != nil },set:{ if !$0 { zoom = nil } })) {
                if let zoom {
                    VStack { Image(nsImage:zoom).resizable().scaledToFit(); Button("Close") { self.zoom = nil }.keyboardShortcut(.cancelAction) }.padding().frame(width:790,height:580)
                }
            }
    }
}
struct Face: View {
    @ObservedObject var m: Workspace
    let card: Card
    let shown: Bool
    var compact = false
    @AppStorage("type") var typing = false
    @AppStorage("size") var size: Double = 21
    @FocusState var focused: Bool
    @State private var draft = ""
    var body: some View {
        VStack(alignment:.leading,spacing:19) {
            HStack {
                Text("QUESTION").captionLabel()
                Spacer()
                Tool("speaker.wave.2","Read question aloud") { m.speak(card.front) }
            }
            CardText(m:m,html:card.front,size:compact ? 21 : size+6,weight:.medium)
            if !compact && typing && !shown {
                TextField("Type your answer for comparison…",text:$draft)
                    .focused($focused).textFieldStyle(.plain).font(.system(size:17)).padding(15).panel(12,.black.opacity(0.16))
                    .onSubmit { focused = false; m.reveal() }.onAppear { focused = true }
            }
            if shown {
                Divider().padding(.top,5)
                if !compact && typing && !draft.clean.isEmpty {
                    Text("YOUR ANSWER").captionLabel()
                    Text(draft).font(.system(size:17)).foregroundStyle(Palette.muted).textSelection(.enabled)
                }
                HStack {
                    Text("ANSWER").font(.system(size:10,weight:.semibold)).tracking(1.3).foregroundStyle(Palette.teal)
                    Spacer()
                    Tool("speaker.wave.2","Read answer aloud") { m.speak(card.back) }
                }
                CardText(m:m,html:card.back,size:compact ? 16 : size)
                if !card.extra.clean.isEmpty {
                    HStack(alignment:.top,spacing:12) {
                        Image(systemName:"lightbulb").foregroundStyle(Palette.teal).font(.system(size:17))
                        CardText(m:m,html:card.extra,size:compact ? 14 : max(15,size-4))
                    }.padding(16).background(Palette.teal.opacity(0.08),in:RoundedRectangle(cornerRadius:13))
                }
            }
        }
    }
}

struct Study: View {
    @ObservedObject var m: Workspace
    let r: Run
    @AppStorage("type") var typing = false
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Button { m.end() } label: { Label("End session",systemImage:"xmark") }.buttonStyle(Pill(compact:true)).help("Esc")
                Spacer()
                Text(r.practice ? "Practice" : "Review").foregroundStyle(r.practice ? Palette.violet : Palette.teal)
                Text("·").foregroundStyle(Palette.faint)
                Text(r.label).lineLimit(1)
                Spacer()
                Tool("arrow.uturn.backward","Undo  ⌘Z") { m.undo() }.disabled(r.undo.isEmpty)
                Tool(typing ? "keyboard.fill" : "keyboard","Type an answer before revealing",typing ? Palette.teal : Palette.muted) { typing.toggle() }
                Tool("gearshape","Settings") { m.sheet = .settings }
            }.font(.system(size:14,weight:.medium)).padding(.horizontal,24).padding(.vertical,15)
            Divider()
            if let card = m.current {
                VStack(spacing:14) {
                    HStack {
                        Text(card.deck.pathLabel).lineLimit(1)
                        Spacer()
                        Text("\(r.index+1) / \(r.order.count)").monospacedDigit()
                    }.font(.system(size:13,weight:.medium)).foregroundStyle(Palette.muted)
                    GeometryReader { geo in
                        Capsule().fill(.white.opacity(0.11)).overlay(alignment:.leading) {
                            Capsule().fill(Palette.teal).frame(width:geo.size.width * CGFloat(r.index+1) / CGFloat(r.order.count))
                        }
                    }.frame(height:4)
                    VStack(spacing:0) {
                        HStack(spacing:6) {
                            Text(card.state(m.now)).font(.system(size:12,weight:.medium)).foregroundStyle(Palette.blue).padding(.horizontal,11).padding(.vertical,5).background(Palette.blue.opacity(0.10),in:Capsule())
                            if let label = card.tags.last?.leaf { Text(label.replacingOccurrences(of:"_",with:" ")).foregroundStyle(Palette.muted).lineLimit(1) }
                            Spacer()
                            Tool(card.starred ? "star.fill" : "star","Star  S",card.starred ? .yellow : Palette.muted) { m.star(card) }
                            Tool("pencil","Edit  E") { m.sheet = .editor(card) }
                            Menu {
                                Button("Bury until tomorrow  B") { m.skip(false) }
                                Button("Suspend card") { m.skip(true) }
                                Button("Read aloud  R") { m.speak(r.shown ? card.back : card.front) }
                            } label: { Image(systemName:"ellipsis.circle").font(.system(size:17)).frame(width:28) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        }.padding(.horizontal,24).padding(.top,19)
                        ScrollView {
                            Face(m:m,card:card,shown:r.shown).padding(.horizontal,40).padding(.top,8).padding(.bottom,30)
                        }.id(card.id)
                    }.frame(maxHeight:.infinity).panel(23,Color.white.opacity(0.045))
                    HStack(spacing:12) {
                        if r.shown {
                            ForEach(Grade.allCases,id:\.self) { grade in
                                Rating(grade:grade,interval:r.practice ? "" : card.forecast(grade,at:m.now,target:m.lib.retention).label) { m.rate(grade) }
                            }
                        } else {
                            Button { m.reveal() } label: {
                                HStack(spacing:18) {
                                    Text("Show answer")
                                    Text(typing ? "↵" : "Space").font(.system(size:11,weight:.medium)).padding(.horizontal,7).padding(.vertical,3).background(.black.opacity(0.1),in:RoundedRectangle(cornerRadius:5))
                                }.padding(.horizontal,12)
                            }.buttonStyle(Pill(primary:true))
                        }
                    }.frame(height:71)
                    Text(r.practice ? "Practice leaves your review schedule unchanged." : r.shown ? "Press 1–4 to rate  ·  Space for Good  ·  ⌘Z to undo" : "S to star  ·  E to edit  ·  B to bury  ·  R to listen")
                        .font(.system(size:12)).foregroundStyle(Palette.muted).opacity(typing && !r.shown ? 0 : 1)
                }.frame(maxWidth:850).padding(.horizontal,40).padding(.vertical,25).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else { summary }
        }
    }
    var summary: some View {
        let ready = r.practice ? [] : m.queue
        let missed = Set(r.missed)
        return VStack(spacing:22) {
            Image(systemName:"checkmark.circle").font(.system(size:48,weight:.light)).foregroundStyle(Palette.teal)
            Text("Session complete").font(.system(size:32,weight:.semibold))
            Text("\(r.results.count) rated  ·  \(r.order.count-r.results.count) skipped" + (r.practice ? "  ·  Schedule unchanged" : "")).foregroundStyle(Palette.muted)
            if !r.practice && ready.isEmpty, let due = m.lib.cards.filter({ $0.deck.under(r.deck) && !$0.hidden(m.now) }).compactMap(\.due).filter({ $0 > m.now }).min() {
                Text("Next review " + due.formatted(.relative(presentation:.named))).foregroundStyle(Palette.teal)
            }
            HStack(spacing:34) {
                ForEach(Grade.allCases,id:\.self) { g in
                    VStack(spacing:8) {
                        Text("\(r.results.filter { $0 == g }.count)").font(.title)
                        Text(g.title).foregroundStyle(g.color)
                    }
                }
            }.padding(22).panel()
            HStack {
                Button("Done") { m.end() }.buttonStyle(Pill())
                if !r.missed.isEmpty {
                    Button("Practice missed") { m.start(m.lib.cards.filter { missed.contains($0.id) && !$0.hidden(m.now) }.shuffled(),practice:true,title:"Missed cards") }.buttonStyle(Pill(primary:true))
                }
                if !ready.isEmpty {
                    Button("Study \(ready.count) ready") { m.start(ready,title:r.label,deck:r.deck) }.buttonStyle(Pill(primary:true))
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
extension Grade {
    var tip: String {
        switch self {
        case .again: "You missed it or needed a hint."
        case .hard: "You recalled it correctly with effort."
        case .good: "You recalled it correctly."
        case .easy: "You recalled it immediately."
        }
    }
    var color: Color { [Color(red:1,green:0.49,blue:0.49),Palette.coral,Palette.teal,Palette.blue][rawValue-1] }
}
struct Rating: View {
    let grade: Grade, interval: String, action: ()->Void
    @State var hover = false
    var body: some View {
        Button(action:action) {
            HStack(spacing:10) {
                Text("\(grade.rawValue)").font(.caption.monospacedDigit()).frame(width:19,height:20).background(grade.color.opacity(0.12),in:RoundedRectangle(cornerRadius:5))
                Text(grade.title).font(.system(size:15,weight:.semibold))
                if !interval.isEmpty { Text(interval).font(.callout.monospacedDigit()).opacity(0.9) }
            }.foregroundStyle(grade.color).frame(maxWidth:.infinity,minHeight:54).panel(14,grade.color.opacity(hover ? 0.2 : 0.09))
        }.buttonStyle(.plain).help(grade.tip).onHover { hover = $0 }
    }
}
