import SwiftUI
import UniformTypeIdentifiers

/// The Android MainActivity screen: "Drawings" and "Plan overlay" tabs over one plan view.
/// Phones (and iPad portrait) stack vertically; iPad landscape puts the controls in a left column.
struct MainView: View {
    @StateObject private var model = AppModel()
    @Environment(\.horizontalSizeClass) private var hSize
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { geo in
            let sideBySide = hSize == .regular && geo.size.width > geo.size.height && UIDevice.current.userInterfaceIdiom == .pad
            VStack(spacing: 0) {
                Text("IRON AXIS  /  TENDON AR")
                    .font(.taRegular(11)).kerning(1.3).foregroundColor(.taTeal)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Text(model.overlayOpen ? "Plan overlay" : "Drawings")
                        .font(.taMedium(26)).foregroundColor(.taInk)
                    Spacer()
                    FieldButton(title: "Info") { model.diagnostics() }.frame(width: 64)
                }
                HStack(spacing: 0) {
                    FieldButton(title: "Drawings", primary: !model.overlayOpen) { model.overlayOpen = false }
                    FieldButton(title: "Plan overlay", primary: model.overlayOpen) { model.applyInputs(); model.overlayOpen = true }
                }
                if sideBySide {
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            if !model.overlayOpen {
                                filesPanel.frame(maxHeight: .infinity)
                                statusStrip
                            }
                            else { Spacer(minLength: 0); toolsPanel }
                        }
                        .frame(width: min(420, geo.size.width * 0.42))
                        PlanView(model: model)
                    }
                    .frame(maxHeight: .infinity)
                } else if model.overlayOpen {
                    PlanView(model: model).frame(maxHeight: .infinity)
                    toolsPanel
                } else {
                    // Android weights: files panel 1.4, plan 1.
                    GeometryReader { inner in
                        VStack(spacing: 0) {
                            filesPanel.frame(height: max(0, (inner.size.height - 80) * 1.4 / 2.4))
                            statusStrip
                            PlanView(model: model).frame(maxHeight: .infinity)
                        }
                    }
                }
                // AdMob banner on the Plan overlay tab only (never on Drawings/home, never on the AR camera).
                // The slot has a fixed height so nothing moves or gets covered when an ad loads.
                if model.overlayOpen && !ScreenshotMode.on {
                    BannerSlot(width: geo.size.width)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, (model.overlayOpen && !ScreenshotMode.on) ? 0 : 10)
            .background(Color.taPaper.ignoresSafeArea())
            .overlay(toastView, alignment: .bottom)
            .overlay(busyView)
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

    // MARK: Drawings tab

    private var filesPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Drawing files").font(.taHeading(18)).foregroundColor(.taInk).padding(.top, 10).padding(.bottom, 5)
                importRow(.ga, "GA plan")
                importRow(.x, "X tendons")
                importRow(.y, "Y tendons")
                FieldButton(title: "Recent") { model.showAllRecents() }
                Text("Project settings").font(.taHeading(18)).foregroundColor(.taInk).padding(.top, 10).padding(.bottom, 5)
                HStack(alignment: .top, spacing: 0) {
                    field("Duct width (mm)", $model.duct, numeric: true)
                    field("Keep-out (mm)", $model.clear, numeric: true)
                    field("Slab t (mm)", $model.slab, numeric: true)
                }
                HStack(alignment: .top, spacing: 0) {
                    field("Project", $model.projectName, numeric: false)
                    field("Level / area", $model.level, numeric: false)
                }
                .padding(.top, 8)
                recentBox
            }
        }
    }

    private func importRow(_ role: DxfRole, _ title: String) -> some View {
        HStack(spacing: 0) {
            FieldButton(title: title) { model.importerRole = role }.frame(width: 105)
            Text(model.fileLabel(role))
                .font(.taRegular(13)).foregroundColor(.taMuted)
                .lineLimit(1).truncationMode(.middle)
                .padding(.leading, 10)
            Spacer(minLength: 0)
        }
        .id("\(role.rawValue)-\(model.revision)")
    }

    private func field(_ label: String, _ text: Binding<String>, numeric: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.taRegular(11)).foregroundColor(.taDarkGray).padding(.leading, 4)
            TextField("", text: text)
                .font(.taRegular(14)).foregroundColor(.black)
                .keyboardType(numeric ? .decimalPad : .default)
                .textInputAutocapitalization(numeric ? .never : .characters)
                .disableAutocorrection(true)
                .focused($focused)
                .padding(.vertical, 6).padding(.horizontal, 4)
            Rectangle().fill(Color.taDarkGray).frame(height: 1).padding(.horizontal, 4)
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var recentBox: some View {
        if !model.recents.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("RECENT DRAWINGS").font(.taBold(11)).foregroundColor(.taDarkGray).padding(.top, 10)
                ForEach(Array(model.recents.prefix(3)), id: \.self) { f in
                    HStack {
                        Text(f.lastPathComponent).font(.taRegular(12)).foregroundColor(.black)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        FieldButton(title: "Open", fontSize: 11) { model.openRecent(f) }.fixedSize()
                    }
                }
                if model.recents.count > 3 {
                    FieldButton(title: "All recent drawings (\(model.recents.count))", fontSize: 11) { model.showAllRecents() }
                }
            }
        }
    }

    private var statusStrip: some View {
        Text(model.statusText)
            .font(.taRegular(12)).foregroundColor(.taInk).lineSpacing(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.taBorder, lineWidth: 1))
            .padding(.vertical, 6)
            .id(model.revision)
    }

    // MARK: Plan overlay tab

    private var toolsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.abText).font(.taRegular(12)).foregroundColor(.taMuted).padding(5).id(model.revision)
            HStack(spacing: 0) {
                FieldButton(title: "Ref A") { model.startPick(1) }
                FieldButton(title: "Ref B") { model.startPick(2) }
                FieldButton(title: "Layers") { model.layers() }
                FieldButton(title: model.unitText) { model.cycleUnits() }
            }
            HStack(spacing: 0) {
                FieldButton(title: "Open AR view", primary: true) { model.startAr() }
                FieldButton(title: "PDF report") { model.pdf() }
                FieldButton(title: "Clear points") { model.clearMarks() }
            }
        }
    }

    @ViewBuilder private var toastView: some View {
        if let t = model.toast {
            ToastView(text: t).padding(.bottom, model.overlayOpen ? 170 : 40).transition(.opacity)
        }
    }

    @ViewBuilder private var busyView: some View {
        if let b = model.busy {
            Text(b).font(.taRegular(13)).foregroundColor(.white)
                .padding(12).background(RoundedRectangle(cornerRadius: 9).fill(Color.black.opacity(0.75)))
        }
    }
}

/// Android Toast look: dark rounded box, white text.
struct ToastView: View {
    let text: String
    var body: some View {
        Text(text).font(.taRegular(14)).foregroundColor(.white).multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color(white: 0.2).opacity(0.92)))
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
    }
}

/// "X file — layers that are tendons" multi-choice list.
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
            Text("\(String(dir)) file — layers that are tendons").font(.taHeading(18)).foregroundColor(.taInk).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(raw.layers, id: \.self) { l in
                        Button {
                            if selected.contains(l) { selected.remove(l) } else { selected.insert(l) }
                        } label: {
                            HStack {
                                Text("\(l)  (\(raw.count(l)))").font(.taRegular(14)).foregroundColor(.taInk)
                                Spacer()
                                Image(systemName: selected.contains(l) ? "checkmark.square.fill" : "square")
                                    .foregroundColor(selected.contains(l) ? .taTeal : .taMuted)
                            }
                            .padding(.vertical, 10)
                        }
                        Divider()
                    }
                }
            }
            HStack(spacing: 0) {
                FieldButton(title: "Cancel") { dismiss() }
                FieldButton(title: "OK", primary: true) { onOK(selected); dismiss() }
            }
        }
        .padding(16)
        .background(Color.taPaper.ignoresSafeArea())
    }
}
