import SwiftUI

extension View {
    func panel(_ radius: CGFloat = 16, _ color: Color = .white.opacity(0.04)) -> some View {
        background(color,in:RoundedRectangle(cornerRadius:radius))
            .overlay { RoundedRectangle(cornerRadius:radius).strokeBorder(Palette.border,lineWidth:0.8).allowsHitTesting(false) }
    }
    func captionLabel() -> some View {
        font(.system(size:10,weight:.semibold)).tracking(1.3).foregroundStyle(Palette.muted)
    }
    func paddedRow(_ active: Bool = false) -> some View { modifier(Hover(active:active)) }
}
struct Hover: ViewModifier {
    let active: Bool
    @State var hover = false
    func body(content: Content) -> some View {
        content.background(active ? Palette.teal.opacity(0.13) : .white.opacity(hover ? 0.065 : 0),in:RoundedRectangle(cornerRadius:9))
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}
struct Pill: ButtonStyle {
    var primary = false
    var compact = false
    @State var hover = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:compact ? 12 : 14,weight:.semibold))
            .padding(.horizontal,compact ? 13 : 20).frame(height:compact ? 32 : 42)
            .foregroundStyle(primary ? Color(red:0.03,green:0.17,blue:0.17) : .white)
            .background(primary ? Palette.teal : .white.opacity(hover ? 0.14 : 0.075),in:Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.12)) }
            .brightness(hover && primary ? 0.08 : 0)
            .opacity(configuration.isPressed ? 0.65 : enabled ? 1 : 0.4).onHover { hover = $0 }
    }
}
struct Tool: View {
    var symbol: String
    var help: String
    var color: Color
    var action: ()->Void
    init(_ symbol: String,_ help: String,_ color: Color = Palette.muted, action:@escaping ()->Void) {
        self.symbol = symbol; self.help = help; self.color = color; self.action = action
    }
    var body: some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:15,weight:.medium)).foregroundStyle(color).frame(width:32,height:32).paddedRow()
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing:11) {
            ZStack {
                RoundedRectangle(cornerRadius:6).fill(Palette.blue.opacity(0.65)).frame(width:22,height:27).rotationEffect(.degrees(-19)).offset(x:-4,y:1)
                RoundedRectangle(cornerRadius:6).fill(Palette.teal.gradient).frame(width:23,height:28).rotationEffect(.degrees(10)).offset(x:3)
                Image(systemName:"sparkle").font(.system(size:15,weight:.bold)).foregroundStyle(Color(red:0.04,green:0.23,blue:0.26)).offset(x:3)
            }.frame(width:34,height:36)
            Text("Recall").font(.system(size:23,weight:.semibold,design:.rounded)).tracking(-0.6)
        }
    }
}

struct Sidebar: View {
    @ObservedObject var m: Workspace
    func item(_ page: Page, _ deck: String = "", _ count: Int? = nil) -> some View {
        let active = m.page == page && (deck == m.selected || page != .today)
        return Button { m.go(page,deck) } label: {
            HStack(spacing:10) {
                Image(systemName:deck.isEmpty ? page.icon : "square.stack.3d.up").frame(width:19)
                Text(deck.isEmpty ? page.rawValue : deck.leaf).lineLimit(1)
                Spacer(minLength:0)
                if let count, count > 0 {
                    Text("\(count)").font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(active ? Palette.teal : Palette.muted)
                }
            }.font(.system(size:13,weight:active ? .semibold : .medium))
                .foregroundStyle(active ? Palette.teal : Color.white.opacity(0.8))
                .padding(.horizontal,11).frame(height:37).paddedRow(active)
        }.buttonStyle(.plain)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            Brand().padding(.leading,10).padding(.top,20).padding(.bottom,24)
            item(.today,"",m.lib.queue("",m.now).count)
            item(.browse)
            item(.stats)
            section("SMART LISTS")
            item(.stars,"",m.lib.cards.lazy.filter(\.starred).count)
            item(.weak,"",m.lib.cards.lazy.filter(\.weak).count)
            HStack {
                Text("DECKS").captionLabel().padding(.leading,11)
                Spacer()
                Tool("plus","New deck") { m.sheet = .deck(nil) }
            }.padding(.top,15)
            ScrollView {
                VStack(spacing:3) {
                    ForEach(m.lib.decks.filter { !$0.contains("::") },id:\.self) { deck in
                        item(.today,deck).contextMenu { DeckMenu(m:m,name:deck) }
                    }
                }
            }
            Divider().padding(.horizontal,8).padding(.vertical,8)
            HStack {
                Button { m.open() } label: { Label("Import",systemImage:"square.and.arrow.down").padding(9).paddedRow() }.buttonStyle(.plain)
                Spacer()
                Tool("gearshape","Settings  ⌘,") { m.sheet = .settings }
            }.foregroundStyle(Palette.muted)
        }.padding(.horizontal,13).padding(.bottom,16).frame(width:215)
            .background(Color.black.opacity(0.11).ignoresSafeArea())
    }
    func section(_ title: String) -> some View {
        Text(title).captionLabel().padding(.leading,11).padding(.top,24).padding(.bottom,6)
    }
}
struct DeckMenu: View {
    @ObservedObject var m: Workspace
    let name: String
    var body: some View {
        Button("Browse cards") { m.go(.browse,name) }
        Button("Practice…") { m.sheet = .practice(m.lib.cards.filter { $0.deck.under(name) }) }
        Button("Rename or move…") { m.sheet = .deck(name) }
        Button("Export Anki deck…") { m.export(backup:false,deck:name) }
        Divider()
        Button("Delete deck…",role:.destructive) { m.deleteDeck = name }
    }
}

struct Currents: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            for i in 0..<38 {
                let f = CGFloat(i)/37
                var path = Path()
                path.move(to:CGPoint(x:w*0.22,y:h*1.08))
                path.addCurve(to:CGPoint(x:w*0.71,y:h*(0.58+0.33*f)),control1:CGPoint(x:w*0.43,y:h*(1.20-f*0.74)),control2:CGPoint(x:w*0.54,y:h*(0.09+f*1.30)))
                path.addCurve(to:CGPoint(x:w*1.14,y:h*(0.08+f*0.26)),control1:CGPoint(x:w*0.86,y:h*(1.01-f*0.84)),control2:CGPoint(x:w*0.86,y:h*(-0.38+f*0.68)))
                context.stroke(path,with:.linearGradient(Gradient(colors:[.clear,Palette.blue.opacity(0.20),Palette.teal.opacity(0.48)]),startPoint:CGPoint(x:w*0.3,y:h),endPoint:CGPoint(x:w,y:0)),lineWidth:0.85)
            }
        }.allowsHitTesting(false)
    }
}
struct GoalRing: View {
    let done: Int, goal: Int
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.09),lineWidth:8)
            Circle().trim(from:0,to:CGFloat(min(1,Double(done)/Double(max(1,goal)))))
                .stroke(AngularGradient(colors:[Palette.blue,Palette.teal],center:.center),style:StrokeStyle(lineWidth:8,lineCap:.round)).rotationEffect(.degrees(-90))
            VStack(spacing:2) {
                Text("\(done)").font(.system(size:30,weight:.medium,design:.rounded)).monospacedDigit()
                Text("of \(goal)").foregroundStyle(Palette.muted).font(.system(size:12))
            }
        }.frame(width:106,height:106)
    }
}

struct DeckCounts {
    var total = 0, fresh = 0, learn = 0, due = 0
    var parent = false
    static func aggregate(_ cards: [Card], names: [String], now: Date) -> [String:DeckCounts] {
        var counts = [String:DeckCounts]()
        for card in cards {
            counts[card.deck,default:DeckCounts()].total += 1
            if card.hidden(now) { continue }
            if let date = card.due {
                guard date <= now else { continue }
                if card.interval > 0 { counts[card.deck]?.due += 1 }
                else { counts[card.deck]?.learn += 1 }
            } else { counts[card.deck]?.fresh += 1 }
        }
        // Roll up one aggregate per subdeck instead of filtering the library per row.
        for name in names.sorted(by:{ $0.utf8.count > $1.utf8.count }) {
            guard let split = name.range(of:"::",options:.backwards) else { continue }
            let key = String(name[..<split.lowerBound])
            let group = counts[name] ?? DeckCounts()
            counts[key,default:DeckCounts()].parent = true
            counts[key]?.total += group.total
            counts[key]?.fresh += group.fresh
            counts[key]?.learn += group.learn
            counts[key]?.due += group.due
        }
        return counts
    }
}

struct Today: View {
    @ObservedObject var m: Workspace
    var body: some View {
        let cards = m.scope, ready = m.queue, today = m.lib.today(m.now).count
        let counts = DeckCounts.aggregate(cards,names:m.lib.decks,now:m.now)
        let decks = m.lib.decks.filter { d in
            d.under(m.selected) && d != m.selected && !m.collapsed.contains(where:{ $0 != d && d.under($0) && $0.under(m.selected) && $0 != m.selected })
        }
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                HStack(alignment:.center) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(m.selected.isEmpty ? m.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased() : "DECK OVERVIEW").captionLabel()
                        Text(m.selected.isEmpty ? "Today" : m.selected.leaf).font(.system(size:32,weight:.semibold)).tracking(-0.8).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Spacer()
                    if !m.selected.isEmpty {
                        Button("All decks") { m.go(.today) }.buttonStyle(Pill(compact:true))
                    }
                    Button { m.sheet = .editor(nil) } label: { Label("Add card",systemImage:"plus") }.buttonStyle(Pill(compact:true))
                }
                HStack(spacing:15) {
                    VStack(alignment:.leading,spacing:11) {
                        let count = ready.count
                        Text(count == 0 ? (cards.isEmpty ? "Start a deck" : "All caught up") : "\(count) card\(count == 1 ? "" : "s") ready")
                            .font(.system(size:31,weight:.semibold,design:.rounded)).tracking(-0.5)
                        if count > 0 {
                            HStack(spacing:16) {
                                metric(ready.filter { $0.due == nil }.count,"new",Palette.blue)
                                metric(ready.filter { $0.due != nil && $0.interval == 0 }.count,"learning",Palette.coral)
                                metric(ready.filter { $0.interval > 0 }.count,"due",Palette.teal)
                            }
                        } else {
                            Text(next(cards)).font(.system(size:13)).foregroundStyle(Palette.muted).lineLimit(2)
                        }
                        HStack(spacing:10) {
                            if count > 0 {
                                Button { m.start(ready) } label: { HStack(spacing:13) { Text("Study now"); Image(systemName:"arrow.right") } }.buttonStyle(Pill(primary:true))
                            } else if cards.isEmpty {
                                Button("Import deck") { m.open() }.buttonStyle(Pill(primary:true))
                            }
                            if !cards.isEmpty {
                                Button { m.sheet = .practice(cards) } label: { Label("Practice",systemImage:"shuffle") }.buttonStyle(Pill(primary:count == 0))
                            }
                        }.padding(.top,12)
                    }.padding(.horizontal,27).frame(maxWidth:.infinity,minHeight:184,alignment:.leading)
                        .background { ZStack { LinearGradient(colors:[Color(red:0.12,green:0.25,blue:0.28).opacity(0.9), Color(red:0.09,green:0.17,blue:0.25).opacity(0.75)],startPoint:.topLeading,endPoint:.bottomTrailing); Currents() } }
                        .clipShape(RoundedRectangle(cornerRadius:20)).panel(20,.clear)
                    Button { m.sheet = .settings } label: {
                        VStack(spacing:17) {
                            Text("DAILY GOAL").captionLabel()
                            GoalRing(done:today,goal:m.lib.goal)
                        }.frame(width:177,height:184).panel(20)
                    }.buttonStyle(.plain).help("Rated answers today across all decks. Click to change your goal.")
                }
                HStack(spacing:10) {
                    Text(m.selected.isEmpty ? "Decks" : "Subdecks").font(.system(size:20,weight:.semibold))
                    Text("\(cards.count) cards").font(.callout).foregroundStyle(Palette.muted)
                    Spacer()
                    if !m.selected.isEmpty {
                        Button("Browse cards") { m.go(.browse,m.selected) }.buttonStyle(Pill(compact:true))
                    }
                    Button { m.sheet = .deck(nil) } label: { Label("New deck",systemImage:"plus").font(.system(size:13,weight:.medium)).foregroundStyle(Palette.teal) }.buttonStyle(.plain)
                }.padding(.top,6)
                if decks.isEmpty {
                    VStack(spacing:14) {
                        Image(systemName:"rectangle.stack").font(.system(size:32)).foregroundStyle(Palette.teal)
                        Text(cards.isEmpty ? "Add cards or import an Anki deck to begin." : "This deck has no subdecks.")
                        if !cards.isEmpty { Button("View \(cards.count) cards") { m.go(.browse,m.selected) }.buttonStyle(Pill(compact:true)) }
                    }.padding(34).frame(maxWidth:.infinity).panel()
                } else {
                    VStack(spacing:0) {
                        HStack(spacing:0) {
                            Text("NAME").padding(.leading,16); Spacer()
                            ForEach(["NEW","LEARN","DUE"],id:\.self) { label in Text(label).frame(width:65) }
                            Color.clear.frame(width:85,height:1)
                        }.captionLabel().frame(height:35)
                        Divider()
                        ForEach(decks,id:\.self) { name in
                            DeckRow(m:m,name:name,counts:counts[name] ?? DeckCounts())
                            if name != decks.last { Divider().padding(.leading,16).opacity(0.55) }
                        }
                    }.panel(16,.black.opacity(0.09)).padding(.top,-9)
                }
            }.frame(maxWidth:1120).padding(.horizontal,32).padding(.top,22).padding(.bottom,35).frame(maxWidth:.infinity)
        }
    }
    func metric(_ n: Int,_ label: String,_ color: Color) -> some View {
        HStack(spacing:6) { Circle().fill(color).frame(width:7,height:7); Text("\(n) \(label)") }.foregroundStyle(.white.opacity(0.83)).font(.system(size:13))
    }
    func next(_ cards: [Card]) -> String {
        if cards.isEmpty { return "Add your first card or bring a deck from Anki." }
        if let d = cards.filter({ !$0.hidden(m.now) }).compactMap(\.due).filter({ $0 > m.now }).min() {
            return "Next review " + d.formatted(.relative(presentation:.named))
        }
        return "No more cards scheduled right now."
    }
}

struct DeckRow: View {
    @ObservedObject var m: Workspace
    let name: String, counts: DeckCounts
    var depth: Int { name.components(separatedBy:"::").count - (m.selected.isEmpty ? 1 : m.selected.components(separatedBy:"::").count+1) }
    var body: some View {
        let parent = counts.parent
        let colors = [Palette.teal,Palette.blue,Palette.violet,Palette.coral,Color.pink.opacity(0.85)]
        let n = name.utf8.reduce(0) { ($0 + Int($1)) % colors.count }
        let symbol = parent ? "square.stack.3d.up" : "rectangle.stack"
        return HStack(spacing:0) {
            if parent {
                Button { if !m.collapsed.insert(name).inserted { m.collapsed.remove(name) } } label: {
                    Image(systemName:m.collapsed.contains(name) ? "chevron.right" : "chevron.down").font(.system(size:10,weight:.bold)).frame(width:27,height:34).contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else { Color.clear.frame(width:27,height:1) }
            Button { m.go(.today,name) } label: {
                HStack(spacing:10) {
                    Image(systemName:symbol).font(.system(size:14,weight:.medium)).foregroundStyle(colors[n % colors.count])
                        .frame(width:30,height:30).background(colors[n % colors.count].opacity(0.11),in:RoundedRectangle(cornerRadius:8))
                    Text(name.leaf).font(.system(size:13,weight:parent ? .semibold : .regular)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength:4)
                }.frame(height:49).contentShape(Rectangle())
            }.buttonStyle(.plain).help("\(name.pathLabel) · \(counts.total) cards")
            number(counts.fresh,Palette.blue)
            number(counts.learn,Palette.coral)
            number(counts.due,Palette.teal)
            Tool("play.fill","Study this deck",Palette.teal) {
                let queue = m.lib.queue(name,Date())
                if queue.isEmpty { m.sheet = .practice(m.lib.cards.filter { $0.deck.under(name) }) }
                else { m.start(queue,title:name.leaf,deck:name) }
            }.padding(.leading,8)
            Menu { DeckMenu(m:m,name:name) } label: { Image(systemName:"ellipsis").frame(width:28,height:30) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(.trailing,11)
        }.padding(.leading,CGFloat(min(6,depth)*17)+4).paddedRow().contextMenu { DeckMenu(m:m,name:name) }
    }
    func number(_ count: Int,_ color: Color) -> some View {
        Text("\(count)").font(.system(size:13,weight:.medium,design:.rounded)).monospacedDigit().foregroundStyle(count == 0 ? Palette.faint : color).frame(width:65)
    }
}
