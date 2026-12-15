import SwiftUI
import UniformTypeIdentifiers

struct FormFrame<Body: View>: View {
    let title: String
    var width: CGFloat = 455
    let submit: String
    var disabled = false
    let action: ()->Void
    @ViewBuilder var contents: Body
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Text(title).font(.system(size:23,weight:.semibold))
            contents
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(Pill(compact:true)).keyboardShortcut(.cancelAction)
                Spacer()
                Button(submit) { dismiss(); action() }.buttonStyle(Pill(primary:true,compact:true)).keyboardShortcut(.return,modifiers:.command).disabled(disabled)
            }.padding(.top,6)
        }.frame(width:width).padding(26).tint(Palette.teal).preferredColorScheme(.dark)
    }
}
struct SheetView: View {
    @ObservedObject var m: Workspace
    let sheet: Sheet
    var body: some View {
        switch sheet {
        case .editor(let c): Editor(m:m,source:c)
        case .deck(let name): DeckEditor(m:m,old:name)
        case .practice(let cards): Practice(m:m,cards:cards)
        case .settings: Preferences(m:m)
        case .importer(let url): ImportView(m:m,url:url)
        }
    }
}

struct ImportView: View {
    @ObservedObject var m: Workspace
    let url: URL
    @State var keep = false
    var body: some View {
        let ext = url.pathExtension.lowercased()
        let backup = ext == "recall"
        FormFrame(title:backup ? "Restore library?" : "Import cards",submit:backup ? "Restore library" : "Import",action:{ m.read(url,keep:keep) }) {
            Label(url.lastPathComponent,systemImage:"doc.zipper").font(.headline).lineLimit(2)
            if backup {
                Text("This replaces the current library and schedule. Recall saves a copy of the previous library in Application Support before restoring.").fixedSize(horizontal:false,vertical:true)
            } else {
                if ["txt","tsv","csv"].contains(ext) {
                    Text("Use UTF-8 text with Front and Back as the first two columns. A header can also name Extra, Tags and Deck.").fixedSize(horizontal:false,vertical:true)
                } else {
                    Toggle("Keep due dates, intervals and suspensions",isOn:$keep)
                    Text("Leave this off for a shared deck. Anki review history and scheduler settings stay in Anki.").foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
                }
                Text("Existing cards with the same import ID are skipped. The source file stays unchanged.").foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
            }
        }.onAppear { keep = backup || ext == "colpkg" || ext.hasPrefix("anki2") }
    }
}
struct DeckEditor: View {
    @ObservedObject var m: Workspace
    let old: String?
    @State var name = ""
    var body: some View {
        let clean = name.clean
        let bad = clean.components(separatedBy:"::").contains { $0.clean.isEmpty } || m.lib.decks.contains(clean) || old.map { clean.under($0) } == true
        FormFrame(title:old == nil ? "New deck" : "Rename or move deck",submit:old == nil ? "Create" : "Save",disabled:bad,action:{ m.rename(old,clean) }) {
            TextField("Deck name",text:$name).textFieldStyle(.roundedBorder)
            Text("Use two colons for a subdeck, like Biology::Genetics.").foregroundStyle(Palette.muted)
            if bad && !clean.isEmpty && old != clean { Text("Choose a unique path with a name at each level.").foregroundStyle(Palette.coral) }
        }.onAppear { name = old ?? (m.selected.isEmpty ? "" : m.selected + "::") }
    }
}
struct Editor: View {
    @ObservedObject var m: Workspace
    let source: Card?
    @State var deck = ""; @State var front = ""; @State var back = ""; @State var extra = ""; @State var tags = ""; @State var kind = "Basic"; @State var issue = ""
    var numbers: [Int] {
        Set(front.matches(Template.deletion).compactMap { Int($0[1]) }.filter { $0 > 0 }).sorted()
    }
    var body: some View {
        let disabled = deck.clean.isEmpty || front.clean.isEmpty || (kind == "Cloze" ? numbers.isEmpty : back.clean.isEmpty)
        FormFrame(title:source == nil ? "Add card" : "Edit card",width:552,submit:source == nil ? "Add" : "Save",disabled:disabled,action:commit) {
            HStack {
                Picker("Deck",selection:$deck) {
                    ForEach(m.lib.decks.isEmpty ? ["Default"] : m.lib.decks,id:\.self) { name in Text(name.pathLabel).tag(name) }
                }
                if source == nil {
                    Picker("Type",selection:$kind) {
                        ForEach(["Basic","Reversed pair","Cloze"],id:\.self) { Text($0).tag($0) }
                    }.frame(width:180)
                }
            }
            field(kind == "Cloze" ? "Text" : "Front",$front,76)
            if kind == "Cloze" {
                Text("Use {{c1::answer::hint}} or {{c2::answer}}. Each number creates a separate card.").foregroundStyle(Palette.muted)
            } else { field("Back",$back,95) }
            field("Extra",$extra,48)
            TextField("Tags separated by spaces",text:$tags).textFieldStyle(.roundedBorder)
            Text(issue.isEmpty ? "Basic HTML is supported. Edits affect this card only.      ⌘↩ to save" : issue).font(.callout).foregroundStyle(issue.isEmpty ? Palette.muted : Palette.coral)
        }.onAppear {
            deck = source?.deck ?? (m.selected.isEmpty ? m.lib.decks.first ?? "Default" : m.selected)
            front = source?.front ?? ""; back = source?.back ?? ""; extra = source?.extra ?? ""; tags = source?.tags.joined(separator:" ") ?? ""
        }
    }
    func field(_ title: String,_ value: Binding<String>,_ h: CGFloat) -> some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button { attach(value) } label: { Label("Attach",systemImage:"paperclip") }.buttonStyle(.plain).foregroundStyle(Palette.teal).font(.callout)
            }
            TextEditor(text:value).font(.system(size:14)).scrollContentBackground(.hidden).padding(7).frame(height:h).panel(9,.black.opacity(0.15))
        }
    }
    func attach(_ field: Binding<String>) {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image,.audio]
        guard p.runModal() == .OK, let file = p.url else { return }
        do {
            let key = try m.storage.addMedia(Data(contentsOf:file),name:file.lastPathComponent)
            field.wrappedValue += (UTType(filenameExtension:file.pathExtension)?.conforms(to:.image) == true ? "<img src=\"\(key)\">" : "[sound:\(key)]")
        } catch { issue = error.localizedDescription }
    }
    func commit() {
        var c = source ?? Card(deck:deck,front:"",back:"")
        c.deck = deck; c.front = front.clean; c.back = back.clean; c.extra = extra.clean; c.tags = tags.tokens
        if kind == "Cloze" {
            c.sibling = UUID().uuidString
            var siblings = [Card]()
            for n in numbers {
                c.id = UUID().uuidString
                c.front = Template.cloze(front,n,false); c.back = Template.cloze(front,n,true); siblings.append(c)
            }
            guard m.add(siblings) else { return }
        } else if kind == "Reversed pair" {
            c.sibling = UUID().uuidString; let forward = c
            c.id = UUID().uuidString; c.front = back.clean; c.back = front.clean
            guard m.add([forward,c]) else { return }
        } else { guard m.update(c) else { return } }
        if source == nil { m.toast("Added to \(deck.leaf)") }
    }
}
struct Practice: View {
    @ObservedObject var m: Workspace
    let cards: [Card]
    @State var subset = "All"; @State var count = 20; @State var shuffle = true; @State var tag = ""
    var body: some View {
        let missed = m.lib.missedToday(m.now)
        let available = cards.filter { c in
            !c.hidden(m.now) && (tag.isEmpty || c.tags.contains(tag)) &&
            (subset == "All" || (subset == "Missed today" && missed.contains(c.id)) || (subset == "Starred" && c.starred) || (subset == "Difficult" && c.weak) || (subset == "New" && c.due == nil))
        }
        let n = min(available.count,count)
        FormFrame(title:"Practice",width:485,submit:"Start \(n) cards",disabled:n == 0,action:{
            m.start(Array((shuffle ? available.shuffled() : available).prefix(n)),practice:true,title:tag.isEmpty ? subset + " cards" : tag.leaf)
        }) {
            Text(subset == "Missed today" ? "Revisit terms you rated Again today. Practice leaves their review dates unchanged." : "Practice as often as you like without changing review dates or your daily goal.").foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
            Picker("Cards",selection:$subset) { ForEach(["All","New","Starred","Difficult","Missed today"],id:\.self) { Text($0).tag($0) } }.pickerStyle(.segmented)
            Picker("Tag",selection:$tag) {
                Text("All tags").tag("")
                ForEach(Set(cards.flatMap(\.tags)).sorted(),id:\.self) { Text($0.pathLabel).tag($0) }
            }
            HStack {
                Picker("Limit",selection:$count) {
                    ForEach([5,10,20,50,100,Int.max],id:\.self) { i in Text(i == Int.max ? "All" : String(i)).tag(i) }
                }.frame(width:150)
                Spacer()
                Toggle("Shuffle",isOn:$shuffle)
            }
            Text("\(available.count) available  ·  Buried and suspended cards are excluded").font(.callout).foregroundStyle(Palette.muted)
        }
    }
}

struct Preferences: View {
    @ObservedObject var m: Workspace
    @AppStorage("appearance") var appearance = Appearance.glass
    @AppStorage("type") var typing = false
    @AppStorage("size") var size: Double = 21
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            Text("Settings").font(.system(size:24,weight:.semibold))
            Picker("Window",selection:$appearance) {
                ForEach(Appearance.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            HStack {
                Text("Answer size")
                Slider(value:$size,in:16...32,step:1)
                Text("\(Int(size)) pt").monospacedDigit()
            }
            Toggle("Type before revealing the answer",isOn:$typing)
            Divider()
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Text("Target retention").font(.headline)
                    Spacer()
                    Text("\(m.lib.retention)%").monospacedDigit().foregroundStyle(Palette.teal)
                    Stepper("Target retention",value:$m.lib.retention,in:85...95).labelsHidden()
                }
                Text("FSRS schedules more reviews at higher targets. Start at 90%. Changes apply as you rate cards.")
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
            }
            Stepper("New cards per day     \(m.lib.daily)",value:$m.lib.daily,in:0...10000,step:1)
            Stepper("Daily answer goal     \(m.lib.goal)",value:$m.lib.goal,in:1...10000,step:1)
            Toggle("Keep related cards on separate days",isOn:$m.lib.burySiblings)
            Text("The new card limit applies across all decks. Due reviews are always included. Changes apply to your next session.").foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                Button("Show library") { NSWorkspace.shared.open(m.storage.root) }
                Button("Back up…") { dismiss(); Task { m.export(backup:true) } }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(Pill(primary:true,compact:true)).keyboardShortcut(.defaultAction)
            }
        }.onChange(of:m.lib.retention) { m.saveSettings() }
        .onChange(of:m.lib.daily) { m.saveSettings() }
        .onChange(of:m.lib.goal) { m.saveSettings() }
        .onChange(of:m.lib.burySiblings) { m.saveSettings() }
        .padding(28).frame(width:475).tint(Palette.teal).preferredColorScheme(.dark)
    }
}
