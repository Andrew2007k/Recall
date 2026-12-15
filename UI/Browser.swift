import SwiftUI
import Charts

struct Browser: View {
    @ObservedObject var m: Workspace
    @FocusState var focus: Bool
    var base: [Card] {
        if m.page == .browse { return m.scope }
        return m.scope.filter { c in (m.page != .weak || c.weak) && (m.page != .stars || c.starred) }
    }
    func matches(_ c: Card, terms: [String]) -> Bool {
        if !m.tag.isEmpty && !c.tags.contains(m.tag) { return false }
        switch m.filter {
        case "New": if c.due != nil || c.hidden(m.now) { return false }
        case "Ready": if c.hidden(m.now) || (c.due ?? .distantFuture) > m.now { return false }
        case "Suspended": if !c.suspended { return false }
        case "Buried": if c.suspended || !c.hidden(m.now) { return false }
        case "Learning": if c.due == nil || c.interval != 0 || c.hidden(m.now) { return false }
        default: break
        }
        if terms.isEmpty { return true }
        let text = c.front+" "+c.back+" "+c.extra+" "+c.deck+" "+c.tags.joined(separator:" ")
        return terms.allSatisfy { text.localizedStandardContains($0) }
    }
    var body: some View {
        let pool = base, terms = m.search.tokens
        let cards = terms.isEmpty && m.tag.isEmpty && m.filter == "All" ? pool : pool.filter { matches($0,terms:terms) }
        let current = cards.first { $0.id == m.preview } ?? cards.first
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                Text(m.page.rawValue).font(.system(size:28,weight:.semibold))
                Text("\(cards.count)").font(.headline).foregroundStyle(Palette.muted)
                Spacer()
                Button { m.sheet = .practice(cards) } label: { Label("Practice",systemImage:"shuffle") }.buttonStyle(Pill(compact:true)).disabled(cards.isEmpty)
                Button { m.sheet = .editor(nil) } label: { Label("Add card",systemImage:"plus") }.buttonStyle(Pill(primary:true,compact:true))
            }
            if m.page == .weak {
                Text("Cards rated Again or Hard last time, plus any with at least three lapses.").foregroundStyle(Palette.muted)
            }
            HStack(spacing:9) {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(Palette.muted)
                    TextField("Search cards or tags",text:$m.search).textFieldStyle(.plain).focused($focus)
                    if !m.search.isEmpty { Button { m.search = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain) }
                }.padding(.horizontal,11).frame(height:34).panel(10,.black.opacity(0.13))
                Picker("Deck",selection:$m.selected) {
                    Text("All decks").tag("")
                    ForEach(m.lib.decks,id:\.self) { Text($0.pathLabel).tag($0) }
                }.labelsHidden().frame(width:146)
                Picker("Tag",selection:$m.tag) {
                    Text("All tags").tag("")
                    ForEach(Set(pool.flatMap(\.tags)).sorted(),id:\.self) { Text($0.pathLabel).tag($0) }
                }.labelsHidden().frame(width:116)
                Picker("Status",selection:$m.filter) {
                    ForEach(["All","New","Ready","Learning","Buried","Suspended"],id:\.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width:115)
            }.onChange(of:m.selected) { m.tag = "" }
            if let current {
                HStack(spacing:0) {
                    ScrollView {
                        LazyVStack(spacing:3) {
                            ForEach(cards) { c in
                                Button { m.preview = c.id } label: {
                                    VStack(alignment:.leading,spacing:7) {
                                        HStack {
                                            if c.starred { Image(systemName:"star.fill").foregroundStyle(.yellow).font(.caption) }
                                            Text(c.deck.leaf).lineLimit(1).foregroundStyle(Palette.muted)
                                            Spacer(minLength:5)
                                            Text(c.state(m.now)).foregroundStyle(Palette.teal)
                                        }.font(.system(size:11))
                                        Text(c.title).font(.system(size:13,weight:.medium)).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)
                                    }.padding(12).paddedRow(c.id == current.id)
                                }.buttonStyle(.plain).contextMenu { actions(c) }
                            }
                        }.padding(8)
                    }.frame(minWidth:245,idealWidth:302,maxWidth:335)
                    Divider()
                    VStack(spacing:0) {
                        HStack {
                            Text(current.deck.leaf).lineLimit(1).font(.headline)
                            Spacer()
                            Tool(current.starred ? "star.fill" : "star","Star",current.starred ? .yellow : Palette.muted) { m.star(current) }
                            Tool("pencil","Edit") { m.sheet = .editor(current) }
                            Menu { actions(current) } label: { Image(systemName:"ellipsis.circle").font(.title3) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        }.padding(.horizontal,20).frame(height:52)
                        Divider()
                        ScrollView {
                            VStack(alignment:.leading,spacing:22) {
                                Face(m:m,card:current,shown:true,compact:true)
                                Divider()
                                Text("\(current.reps) reviews   ·   \(current.lapses) lapses   ·   \(current.interval)d interval").foregroundStyle(Palette.muted)
                                ForEach(Array(Set(current.tags)).sorted(),id:\.self) { t in
                                    Button { m.tag = t } label: { Label(t.pathLabel,systemImage:"tag").font(.callout).multilineTextAlignment(.leading).foregroundStyle(Palette.blue) }.buttonStyle(.plain)
                                }
                            }.padding(22)
                        }.id(current.id)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.white.opacity(0.025))
                }.panel(15,.black.opacity(0.09)).clipShape(RoundedRectangle(cornerRadius:15))
            } else {
                ContentUnavailableView(m.page == .stars && pool.isEmpty ? "No starred cards" : "No matching cards",systemImage:m.page.icon,description:Text(m.page == .stars ? "Star a card during a review or in the browser." : "Try another filter or add cards to this deck."))
                    .frame(maxWidth:.infinity,maxHeight:.infinity).panel()
            }
        }.padding(26).onReceive(NotificationCenter.default.publisher(for:.init("RecallFocus"))) { _ in focus = true }
    }
    @ViewBuilder func actions(_ c: Card) -> some View {
        Button("Edit…") { m.sheet = .editor(c) }
        Button(c.starred ? "Remove star" : "Star") { m.star(c) }
        Button(c.suspended ? "Resume" : "Suspend") { m.suspend(c) }
        Button(c.buried ?? .distantPast > m.now ? "Unbury" : "Bury until tomorrow") {
            var changed = c
            changed.buried = (c.buried ?? .distantPast) > m.now ? nil : Calendar.current.date(byAdding:.day,value:1,to:Calendar.current.startOfDay(for:m.now))
            m.update(changed)
        }
        Button("Set due today") {
            var changed = c
            changed.suspended = false; changed.buried = nil; changed.due = m.now; m.update(changed)
        }
        Divider()
        Button("Delete card…",role:.destructive) { m.confirm = c }
    }
}

struct Stats: View {
    @ObservedObject var m: Workspace
    let cal = Calendar.current
    struct Daily: Identifiable {
        let id: Date
        var count: Int
    }
    var body: some View {
        let log = m.lib.log, today = m.lib.today(m.now), start = cal.startOfDay(for:m.now)
        var groups = [Date:Int](), forecast = [Date:Int]()
        for item in log { groups[cal.startOfDay(for:item.date),default:0] += 1 }
        for card in m.lib.cards where !card.suspended {
            if let due = card.due { forecast[cal.startOfDay(for:due),default:0] += 1 }
        }
        let past = (-13...0).map { i -> Daily in
            let d = cal.date(byAdding:.day,value:i,to:start)!
            return Daily(id:d,count:groups[d] ?? 0)
        }
        let future = (1...14).map { i -> Daily in
            let d = cal.date(byAdding:.day,value:i,to:start)!
            return Daily(id:d,count:forecast[d] ?? 0)
        }
        return ScrollView {
            VStack(alignment:.leading,spacing:22) {
                Text("Statistics").font(.system(size:30,weight:.semibold))
                HStack(spacing:12) {
                    stat("Rated today",String(today.count),Palette.teal)
                    stat("Study time","\(today.reduce(0){ $0+$1.seconds } / 60) min",Palette.blue)
                    stat("Day streak",String(streak(groups,start)),Palette.coral)
                    stat("Recall rate",log.isEmpty ? "—" : "\(100 * log.filter { $0.grade != .again }.count / max(1,log.count))%",Palette.violet)
                }
                graph("Reviews over the last 14 days",past,Palette.teal)
                graph("Scheduled over the next 14 days",future,Palette.blue)
                HStack {
                    ForEach(Grade.allCases,id:\.self) { g in stat(g.title,String(log.filter { $0.grade == g }.count),g.color) }
                }
                Text("Recall rate counts all scheduled ratings except Again as successful. Practice sessions are excluded. Study time is for today, capped at two minutes per answer.")
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
            }.padding(30)
        }
    }
    func streak(_ groups: [Date:Int],_ start: Date) -> Int {
        var date = groups[start] != nil ? start : cal.date(byAdding:.day,value:-1,to:start)!
        var count = 0
        while groups[date] != nil { count += 1; date = cal.date(byAdding:.day,value:-1,to:date)! }
        return count
    }
    func stat(_ title: String,_ value: String,_ color: Color) -> some View {
        VStack(alignment:.leading,spacing:7) {
            Text(title).foregroundStyle(Palette.muted)
            Text(value).font(.system(size:26,weight:.semibold,design:.rounded)).foregroundStyle(color)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(16).panel()
    }
    func graph(_ title: String,_ data: [Daily],_ color: Color) -> some View {
        VStack(alignment:.leading,spacing:18) {
            Text(title).font(.headline)
            Chart(data) { d in
                BarMark(x:.value("Day",d.id,unit:.day),y:.value("Cards",d.count)).foregroundStyle(color.gradient).cornerRadius(5)
                    .annotation(position:.top) { if d.count > 0 { Text("\(d.count)").font(.caption2) } }
            }.chartYScale(domain:0...max(4,(data.map(\.count).max() ?? 0)*6/5)).frame(height:146)
                .overlay { if data.allSatisfy({ $0.count == 0 }) { Text("No reviews in this period").foregroundStyle(Palette.muted) } }
        }.padding(20).panel()
    }
}
