import SwiftUI
import UniformTypeIdentifiers

/// "Drawings" and "Plan", the same two screens as Android.
/// Phones (and iPad portrait) show one at a time; iPad landscape keeps the plan on the right.
struct MainView: View {
    @StateObject private var model = AppModel()
    @Environment(\.horizontalSizeClass) private var hSize
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { geo in
            let sideBySide = hSize == .regular && geo.size.width > geo.size.height && UIDevice.current.userInterfaceIdiom == .pad
            VStack(spacing: 0) {
                titleBar
                screenSwitch.padding(.top, Theme.pad)
                if sideBySide {
                    HStack(spacing: Theme.pad) {
                        VStack(spacing: 0) {
                            if model.overlayOpen { Spacer(minLength: 0); toolsPanel } else { filesPanel }
                        }
                        .frame(width: min(420, geo.size.width * 0.42))
                        planCard
                    }
                    .frame(maxHeight: .infinity)
                } else if model.overlayOpen {
                    planCard.frame(maxHeight: .infinity)
                    toolsPanel
                } else {
                    filesPanel.frame(maxHeight: .infinity)
                }
                // AdMob banner on the Plan screen only (never on Drawings, never on the AR camera).
                // The slot has a fixed height so nothing moves or gets covered when an ad loads.
                if model.overlayOpen && !focused {
                    BannerSlot(width: geo.size.width - 2 * Theme.pad)
                }
            }
            .padding(.horizontal, Theme.pad)
            .padding(.top, Theme.pad)
            .background(Color.taPaper.ignoresSafeArea())
            .overlay(toastView, alignment: .bottom)
        }
        .onAppear { AdsManager.shared.start() }
        .onOpenURL { model.receive($0) }
        .fullScreenCover(isPresented: $model.showAR, onDismiss: { model.changed() }) { ARScreen() }
        .sheet(item: $model.layerSheet) { s in
            LayerPickerView(dir: s.dir, raw: s.raw, selected: s.dir == "X" ? model.p.layersX : model.p.layersY) { set in
                model.setLayers(s.dir, set)
            }
        }
        .fileImporter(isPresented: Binding(get: { model.importerRole != nil }, set: { if !$0 { model.importerRole = nil } }),
                      allowedContentTypes: [.dxf, .data], allowsMultipleSelection: false) { result in
            let role = model.importerRole ?? .ga
            model.importerRole = nil
            if case .success(let urls) = result, let u = urls.first { model.load(role, url: u) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = false }
            }
        }
    }

    private var titleBar: some View {
        HStack(alignment: .center, spacing: Theme.pad) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Tendon AR").font(.taBold(Theme.title)).foregroundColor(.taInk).lineLimit(1)
                Text(model.jobText).font(.taRegular(Theme.small)).foregroundColor(.taMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            FieldButton(title: "Info") { model.diagnostics() }.frame(width: 72)
        }
    }

    private var screenSwitch: some View {
        HStack(spacing: 0) {
            segment("Drawings", selected: !model.overlayOpen) { model.overlayOpen = false }
            segment("Plan", selected: model.overlayOpen) { focused = false; model.applyInputs(); model.overlayOpen = true }
        }
        .padding(Theme.gap / 2)
        .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Color.taSoft))
    }

    private func segment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.taBold(Theme.body)).foregroundColor(selected ? .taInk : .taMuted)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: Theme.controlRadius - 2).fill(selected ? Color.white : Color.clear))
                .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var planCard: some View {
        PlanView(model: model)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .padding(.top, Theme.pad)
    }

    // MARK: Drawings screen

    private var filesPanel: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                FieldGroup(title: "Drawings") {
                    importRow(.x, "X tendons", PlanPainter.red)
                    RowLine()
                    importRow(.y, "Y tendons", PlanPainter.blue)
                    RowLine()
                    importRow(.ga, "GA plan", PlanPainter.grey)
                }
                if let b = model.busy {
                    Text(b).font(.taRegular(Theme.small)).foregroundColor(.taMuted)
                        .padding(.horizontal, Theme.pad).padding(.top, Theme.gap)
                }
                FieldGroup(title: "Drilling limits") {
                    number("Duct width", $model.duct)
                    RowLine()
                    number("Keep-out", $model.clear)
                    RowLine()
                    number("Slab thickness", $model.slab)
                }
                FieldGroup(title: "Job") {
                    words("Project", $model.projectName)
                    RowLine()
                    words("Level", $model.level)
                }
                FieldGroup(title: "DXF reading") {
                    choice("Units", model.unitText) { model.chooseUnits() }
                    RowLine()
                    choice("Tendon layers", model.layerText) { model.layers() }
                }
                recentBox
            }
            .padding(.bottom, Theme.pad)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// The short stroke is the colour of that drawing on the plan and in AR. File names wrap instead of being cut.
    private func importRow(_ role: DxfRole, _ title: String, _ colour: UIColor) -> some View {
        Button { model.importerRole = role } label: {
            HStack(spacing: 12) {
                Rectangle().fill(Color(colour)).frame(width: 16, height: 4)
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.fileName(role) ?? title).font(.taRegular(Theme.body)).foregroundColor(.taInk)
                    Text(model.fileDetail(role, title)).font(.taRegular(Theme.small)).foregroundColor(.taMuted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(model.fileName(role) == nil ? "Add" : "Change").font(.taBold(Theme.body)).foregroundColor(.taTeal)
            }
        }
        .buttonStyle(RowButtonStyle())
        .id("\(role.rawValue)-\(model.revision)")
    }

    private func number(_ label: String, _ text: Binding<String>) -> some View {
        HStack(spacing: Theme.gap) {
            Text(label).font(.taRegular(Theme.body)).foregroundColor(.taInk)
            TextField("0", text: text)
                .font(.taRegular(Theme.body)).foregroundColor(.taInk)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .focused($focused)
            Text("mm").font(.taRegular(Theme.body)).foregroundColor(.taMuted)
        }
        .padding(.horizontal, Theme.pad).frame(minHeight: 56)
    }

    private func words(_ label: String, _ text: Binding<String>) -> some View {
        HStack(spacing: 0) {
            Text(label).font(.taRegular(Theme.body)).foregroundColor(.taInk).frame(width: 88, alignment: .leading)
            TextField("Not set", text: text)
                .font(.taRegular(Theme.body)).foregroundColor(.taInk)
                .textInputAutocapitalization(.words).disableAutocorrection(true)
                .focused($focused)
        }
        .padding(.horizontal, Theme.pad).frame(minHeight: 56)
    }

    private func choice(_ label: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label).font(.taRegular(Theme.body)).foregroundColor(.taInk)
                Spacer(minLength: Theme.gap)
                Text(value).font(.taBold(Theme.body)).foregroundColor(.taTeal)
            }
        }
        .buttonStyle(RowButtonStyle())
    }

    @ViewBuilder private var recentBox: some View {
        if !model.recents.isEmpty {
            FieldGroup(title: "Recent") {
                ForEach(Array(model.recents.prefix(3)), id: \.self) { f in
                    if f != model.recents.first { RowLine() }
                    Button { model.openRecent(f) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(f.lastPathComponent).font(.taRegular(Theme.body)).foregroundColor(.taInk)
                            Text(model.when(f)).font(.taRegular(Theme.small)).foregroundColor(.taMuted)
                        }
                        .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(RowButtonStyle())
                }
                if model.recents.count > 3 {
                    RowLine()
                    choice("All drawings", "\(model.recents.count)") { model.showAllRecents() }
                }
            }
        }
    }

    // MARK: Plan screen

    private var toolsPanel: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            Text(model.pointsText).font(.taRegular(Theme.small)).foregroundColor(.taMuted).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.gap).id(model.revision)
            HStack(spacing: Theme.gap) {
                FieldButton(title: "Point A") { model.startPick(1) }
                FieldButton(title: "Point B") { model.startPick(2) }
            }
            FieldButton(title: "Open AR view", primary: true) { model.startAr() }
            HStack(spacing: Theme.gap) {
                FieldButton(title: "PDF report") { model.pdf() }
                FieldButton(title: "Clear points") { model.clearMarks() }
            }
        }
        .padding(.bottom, Theme.gap)
    }

    @ViewBuilder private var toastView: some View {
        if let t = model.toast {
            ToastView(text: t).padding(.bottom, Theme.pad).transition(.opacity)
        }
    }
}

/// Short message over the page: ink box, white text, left-aligned.
struct ToastView: View {
    let text: String
    var body: some View {
        Text(text).font(.taRegular(Theme.body)).foregroundColor(.white).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.pad)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Color.taInk))
            .padding(.horizontal, Theme.pad)
            .allowsHitTesting(false)
    }
}

/// "X tendon layers" multi-choice list.
struct LayerPickerView: View {
    let dir: Character
    let raw: RawDxf
    @State var selected: Set<String>
    let onOK: (Set<String>) -> Void
    @Environment(\.dismiss) private var dismiss

    init(dir: Character, raw: RawDxf, selected: Set<String>, onOK: @escaping (Set<String>) -> Void) {
        self.dir = dir; self.raw = raw; self.onOK = onOK
        _selected = State(initialValue: selected)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(String(dir)) tendon layers").font(.taBold(Theme.title)).foregroundColor(.taInk)
                .padding(.bottom, Theme.pad)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(raw.layers, id: \.self) { l in
                        if l != raw.layers.first { RowLine() }
                        Button {
                            if selected.contains(l) { selected.remove(l) } else { selected.insert(l) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(l).font(.taRegular(Theme.body)).foregroundColor(.taInk)
                                    Text("\(raw.count(l)) lines").font(.taRegular(Theme.small)).foregroundColor(.taMuted)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: selected.contains(l) ? "checkmark.square.fill" : "square")
                                    .foregroundColor(selected.contains(l) ? .taTeal : .taMuted)
                            }
                        }
                        .buttonStyle(RowButtonStyle())
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
            HStack(spacing: Theme.gap) {
                FieldButton(title: "Cancel") { dismiss() }
                FieldButton(title: "Use layers", primary: true) { onOK(selected); dismiss() }
            }
            .padding(.top, Theme.pad)
        }
        .padding(Theme.pad)
        .background(Color.taPaper.ignoresSafeArea())
    }
}
