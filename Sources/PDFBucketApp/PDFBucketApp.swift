import AppKit
import CoreGraphics
import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct PDFBucketApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 560, idealWidth: 620, maxWidth: 700, minHeight: 760, idealHeight: 820, maxHeight: 980)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 620, height: 900)
        .windowResizability(.automatic)
    }
}

struct ProcessingOptions {
    enum WorkMode: String, CaseIterable, Identifiable {
        case transform = "Transformar"
        case merge = "Unir PDFs"
        case split = "Dividir PDF"
        case rotate = "Rotar"

        var id: String { rawValue }
    }

    enum MergeOrder: String, CaseIterable, Identifiable {
        case manual = "Manual"
        case name = "Por nombre"

        var id: String { rawValue }
    }

    enum SplitMode: String, CaseIterable, Identifiable {
        case individual = "Páginas individuales"
        case ranges = "Por rangos"
        case specific = "Páginas específicas"

        var id: String { rawValue }
    }

    enum RotateTarget: String, CaseIterable, Identifiable {
        case all = "Todo el documento"
        case specific = "Páginas específicas"

        var id: String { rawValue }
    }

    enum RotateAngle: Int, CaseIterable, Identifiable {
        case deg90 = 90
        case deg180 = 180
        case deg270 = 270

        var id: Int { rawValue }
    }

    enum PasswordMode {
        case none
        case add
        case remove
    }

    enum SlimQuality: String, CaseIterable, Identifiable {
        case screen
        case ebook
        case printer

        var id: String { rawValue }

        var dpi: Double {
            switch self {
            case .screen:
                return 96
            case .ebook:
                return 130
            case .printer:
                return 180
            }
        }

        var title: String {
            switch self {
            case .screen:
                return "screen"
            case .ebook:
                return "ebook"
            case .printer:
                return "printer"
            }
        }

        var detail: String {
            switch self {
            case .screen:
                return "baja"
            case .ebook:
                return "media"
            case .printer:
                return "alta"
            }
        }
    }

    var workMode: WorkMode = .transform
    var mergeOrder: MergeOrder = .manual
    var splitMode: SplitMode = .individual
    var splitRangesText = "1-5,6-10"
    var splitPagesText = "1,3,7"
    var rotateTarget: RotateTarget = .all
    var rotatePagesText = "1,3,7"
    var rotateAngle: RotateAngle = .deg90
    var passwordMode: PasswordMode = .none
    var currentPassword = ""
    var newPassword = ""
    var confirmPassword = ""
    var removeBlankPages = false
    var slimPDF = false
    var slimQuality: SlimQuality = .ebook
    var addWatermark = false
    var watermarkText = "CONFIDENCIAL"
    var addPageNumbers = false
    var cleanMetadata = false
    var signPDF = false
    var signaturePage = 1
    var signatureScale: Double = 0.22
    var signatureCenterX: Double = 0.78
    var signatureCenterY: Double = 0.14
    var signatureOpacity: Double = 0.65
    var signatureIntensity: Double = 1.0
    var signatureColorRed: Double = 0.10
    var signatureColorGreen: Double = 0.10
    var signatureColorBlue: Double = 0.10

    var signatureColor: Color {
        get {
            Color(red: signatureColorRed, green: signatureColorGreen, blue: signatureColorBlue)
        }
        set {
            let ns = NSColor(newValue)
            signatureColorRed = Double(ns.redComponent)
            signatureColorGreen = Double(ns.greenComponent)
            signatureColorBlue = Double(ns.blueComponent)
        }
    }

    var signatureNSColor: NSColor {
        NSColor(
            red: CGFloat(signatureColorRed),
            green: CGFloat(signatureColorGreen),
            blue: CGFloat(signatureColorBlue),
            alpha: 1.0
        )
    }
}

struct StoredSignature: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    let fileName: String
    let createdAt: Date
}

@MainActor
final class AppModel: ObservableObject {
    @Published var files: [URL] = []
    @Published var options = ProcessingOptions()
    @Published var outputDirectory: URL?
    @Published var logs: [String] = []
    @Published var isProcessing = false
    @Published var showingReorderSheet = false
    @Published var showingSignatureSheet = false
    @Published var showingSignatureLibrarySheet = false
    @Published var signaturePNGData: Data?
    @Published var signatures: [StoredSignature] = []
    @Published var selectedSignatureID: UUID?
    @Published var selectedSignatureName: String?

    init() {
        reloadSignatures()
    }

    func addFiles(_ urls: [URL]) {
        let accepted = urls
            .filter { Self.isSupportedInputURL($0) }
            .filter { !files.contains($0) }

        files.append(contentsOf: accepted)
        if !accepted.isEmpty {
            appendLog("Añadidos \(accepted.count) archivo(s)")
        }
    }

    func appendLog(_ message: String) {
        logs.append(message)
    }

    func clear() {
        files.removeAll()
        logs.removeAll()
    }

    func useStoredSignature() {
        if signatures.isEmpty {
            appendLog("No hay firmas guardadas")
            return
        }
        showingSignatureLibrarySheet = true
    }

    func selectSignature(_ signature: StoredSignature) {
        let url = Self.signaturesDirectoryURL().appendingPathComponent(signature.fileName)
        guard let data = try? Data(contentsOf: url) else {
            appendLog("No se pudo cargar la firma seleccionada")
            return
        }
        signaturePNGData = data
        selectedSignatureID = signature.id
        selectedSignatureName = signature.name
        appendLog("Firma cargada: \(signature.name)")
    }

    func signaturePreview(for signature: StoredSignature) -> NSImage? {
        let url = Self.signaturesDirectoryURL().appendingPathComponent(signature.fileName)
        return NSImage(contentsOf: url)
    }

    func addSignature(named name: String, imageData: Data) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            appendLog("El nombre de la firma no puede estar vacío")
            return
        }

        let id = UUID()
        let fileName = "\(id.uuidString).png"
        let entry = StoredSignature(id: id, name: trimmed, fileName: fileName, createdAt: Date())
        let fileURL = Self.signaturesDirectoryURL().appendingPathComponent(fileName)

        do {
            try FileManager.default.createDirectory(
                at: Self.signaturesDirectoryURL(),
                withIntermediateDirectories: true,
                attributes: nil
            )
            try imageData.write(to: fileURL, options: .atomic)
            signatures.insert(entry, at: 0)
            try saveSignaturesIndex()
            selectSignature(entry)
            appendLog("Firma guardada: \(trimmed)")
        } catch {
            appendLog("No se pudo guardar la firma: \(error.localizedDescription)")
        }
    }

    func deleteSignature(_ signature: StoredSignature) {
        let fileURL = Self.signaturesDirectoryURL().appendingPathComponent(signature.fileName)
        do {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
            signatures.removeAll { $0.id == signature.id }
            try saveSignaturesIndex()
            if selectedSignatureID == signature.id {
                if let first = signatures.first {
                    selectSignature(first)
                } else {
                    signaturePNGData = nil
                    selectedSignatureID = nil
                    selectedSignatureName = nil
                }
            }
            appendLog("Firma eliminada: \(signature.name)")
        } catch {
            appendLog("No se pudo eliminar la firma: \(error.localizedDescription)")
        }
    }

    private func reloadSignatures() {
        signatures = (try? loadSignaturesIndex()) ?? []
        if let first = signatures.first {
            selectSignature(first)
        } else {
            signaturePNGData = nil
            selectedSignatureID = nil
            selectedSignatureName = nil
        }
    }

    private func loadSignaturesIndex() throws -> [StoredSignature] {
        let indexURL = Self.signaturesIndexURL()
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            return []
        }
        let data = try Data(contentsOf: indexURL)
        let decoded = try JSONDecoder().decode([StoredSignature].self, from: data)
        return decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func saveSignaturesIndex() throws {
        let data = try JSONEncoder().encode(signatures)
        try FileManager.default.createDirectory(
            at: Self.appSupportDirectoryURL(),
            withIntermediateDirectories: true,
            attributes: nil
        )
        try data.write(to: Self.signaturesIndexURL(), options: .atomic)
    }

    private static func appSupportDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return base.appendingPathComponent("PDFBucket", isDirectory: true)
    }

    private static func signaturesDirectoryURL() -> URL {
        appSupportDirectoryURL().appendingPathComponent("signatures", isDirectory: true)
    }

    private static func signaturesIndexURL() -> URL {
        appSupportDirectoryURL().appendingPathComponent("signatures.json")
    }

    func moveFileUp(at index: Int) {
        guard index > 0, index < files.count else { return }
        files.swapAt(index, index - 1)
    }

    func moveFileDown(at index: Int) {
        guard index >= 0, index < files.count - 1 else { return }
        files.swapAt(index, index + 1)
    }

    func orderedFilesForMerge() -> [URL] {
        switch options.mergeOrder {
        case .manual:
            return files
        case .name:
            return files.sorted {
                $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
            }
        }
    }

    var hasImagesInQueue: Bool {
        files.contains { Self.isSupportedImageURL($0) }
    }

    var firstPDFPageCount: Int {
        guard let first = files.first,
              let doc = PDFDocument(url: first) else {
            return 1
        }
        return max(1, doc.pageCount)
    }

    func toggleAddPassword() {
        options.passwordMode = options.passwordMode == .add ? .none : .add
    }

    func toggleRemovePassword() {
        options.passwordMode = options.passwordMode == .remove ? .none : .remove
    }

    func run() {
        guard !files.isEmpty else {
            appendLog("No hay PDFs para procesar")
            return
        }

        let imageFiles = files.filter { Self.isSupportedImageURL($0) }
        if !imageFiles.isEmpty, options.workMode != .merge {
            appendLog("Hay imágenes en cola. Usa 'Crear PDF' para combinarlas con PDFs.")
            return
        }

        if options.workMode == .transform, options.passwordMode == .add {
            guard !options.newPassword.isEmpty else {
                appendLog("La nueva contraseña no puede estar vacía")
                return
            }
            guard options.newPassword == options.confirmPassword else {
                appendLog("La confirmación de contraseña no coincide")
                return
            }
        }
        if options.workMode == .transform,
           options.addWatermark,
           options.watermarkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendLog("El texto de la marca de agua no puede estar vacío")
            return
        }
        if options.workMode == .transform, options.signPDF, signaturePNGData == nil {
            appendLog("Carga o selecciona una firma antes de ejecutar")
            return
        }

        isProcessing = true
        logs.removeAll(keepingCapacity: true)

        let selectedFiles = files
        let selectedOptions = options
        let outDir = outputDirectory
        let signatureData = signaturePNGData

        Task.detached {
            do {
                switch selectedOptions.workMode {
                case .transform:
                    for file in selectedFiles {
                        await MainActor.run {
                            self.appendLog("Procesando: \(file.lastPathComponent)")
                        }
                        let savedURL = try PDFProcessor.process(
                            inputURL: file,
                            options: selectedOptions,
                            outputDirectory: outDir,
                            signatureData: signatureData
                        )
                        await MainActor.run {
                            self.appendLog("OK: \(savedURL.path)")
                        }
                    }
                case .merge:
                    let merged = try PDFProcessor.merge(
                        inputURLs: await MainActor.run { self.orderedFilesForMerge() },
                        outputDirectory: outDir
                    )
                    await MainActor.run {
                        self.appendLog("Unión completada: \(merged.path)")
                    }
                case .split:
                    for file in selectedFiles {
                        await MainActor.run {
                            self.appendLog("Dividiendo: \(file.lastPathComponent)")
                        }
                        let outputs = try PDFProcessor.split(
                            inputURL: file,
                            mode: selectedOptions.splitMode,
                            rangesText: selectedOptions.splitRangesText,
                            pagesText: selectedOptions.splitPagesText,
                            outputDirectory: outDir
                        )
                        await MainActor.run {
                            self.appendLog("Generados \(outputs.count) archivos para \(file.lastPathComponent)")
                        }
                    }
                case .rotate:
                    for file in selectedFiles {
                        await MainActor.run {
                            self.appendLog("Rotando: \(file.lastPathComponent)")
                        }
                        let savedURL = try PDFProcessor.rotate(
                            inputURL: file,
                            target: selectedOptions.rotateTarget,
                            pagesText: selectedOptions.rotatePagesText,
                            angle: selectedOptions.rotateAngle.rawValue,
                            outputDirectory: outDir
                        )
                        await MainActor.run {
                            self.appendLog("OK: \(savedURL.path)")
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    self.appendLog("ERROR: \(error.localizedDescription)")
                }
            }

            await MainActor.run {
                self.isProcessing = false
                self.appendLog("Listo")
            }
        }
    }

    var outputSummary: String {
        if let outputDirectory {
            return outputDirectory.path
        }
        return "Misma carpeta que cada PDF"
    }

    private static func isSupportedInputURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return true }
        return isSupportedImageURL(url)
    }

    static func isSupportedImageURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "heic", "tiff", "tif", "bmp", "gif"].contains(ext)
    }
}

struct ContentView: View {
    private enum TransformOptionsPanel {
        case password
        case slim
        case watermark
        case signature
    }

    private enum ActionKey: Hashable {
        case merge
        case split
        case rotate
        case reorder
        case passwordAdd
        case passwordRemove
        case removeBlank
        case slim
        case watermark
        case sign
        case pageNumbers
        case cleanMetadata
    }

    @StateObject private var model = AppModel()
    @State private var dropTargeted = false
    @State private var showingSettings = false
    @State private var activeTransformPanel: TransformOptionsPanel?
    @State private var selectedAction: ActionKey?
    @State private var pendingSignatureData: Data?
    @State private var pendingSignatureName: String = ""
    @State private var showNewPassword = false
    @State private var showConfirmPassword = false
    @State private var showCurrentPassword = false
    private let actionColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.93, green: 0.96, blue: 1.0),
                    Color(red: 0.95, green: 0.98, blue: 0.98),
                    Color(red: 0.98, green: 0.96, blue: 0.94)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: true) {
                    VStack(spacing: 12) {
                        topBar
                        dropCube
                        tasksPanel
                        passwordPanel
                        fileList
                        logsPanel
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                footerBar
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(model: model)
        }
        .sheet(isPresented: $model.showingReorderSheet) {
            if let first = model.files.first {
                PageReorderSheet(inputURL: first, outputDirectory: model.outputDirectory) { message in
                    model.appendLog(message)
                }
            } else {
                Text("No hay PDF seleccionado")
                    .padding()
            }
        }
        .sheet(isPresented: $model.showingSignatureSheet) {
            if let first = model.files.first,
               let signatureData = model.signaturePNGData,
               let signatureImage = NSImage(data: signatureData) {
                SignaturePlacementSheet(
                    inputURL: first,
                    signatureImage: signatureImage,
                    scale: Binding(
                        get: { model.options.signatureScale },
                        set: { model.options.signatureScale = $0 }
                    ),
                    centerX: Binding(
                        get: { model.options.signatureCenterX },
                        set: { model.options.signatureCenterX = $0 }
                    ),
                    centerY: Binding(
                        get: { model.options.signatureCenterY },
                        set: { model.options.signatureCenterY = $0 }
                    ),
                    opacity: Binding(
                        get: { model.options.signatureOpacity },
                        set: { model.options.signatureOpacity = $0 }
                    ),
                    intensity: Binding(
                        get: { model.options.signatureIntensity },
                        set: { model.options.signatureIntensity = $0 }
                    ),
                    inkColor: Binding(
                        get: { model.options.signatureColor },
                        set: { model.options.signatureColor = $0 }
                    ),
                    pageNumber: Binding(
                        get: { model.options.signaturePage },
                        set: { model.options.signaturePage = $0 }
                    ),
                    maxPageCount: model.firstPDFPageCount
                )
            } else {
                Text("Carga una firma para previsualizar")
                    .padding()
            }
        }
        .sheet(isPresented: $model.showingSignatureLibrarySheet) {
            SignatureLibrarySheet(
                signatures: model.signatures,
                previewForSignature: { signature in
                    model.signaturePreview(for: signature)
                },
                onDelete: { signature in
                    model.deleteSignature(signature)
                }
            ) { signature in
                model.selectSignature(signature)
                model.showingSignatureLibrarySheet = false
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.84), value: model.options.passwordMode)
        .animation(.spring(response: 0.25, dampingFraction: 0.84), value: model.options.slimPDF)
        .animation(.spring(response: 0.25, dampingFraction: 0.84), value: model.options.addWatermark)
        .animation(.spring(response: 0.25, dampingFraction: 0.84), value: model.options.workMode)
        .onAppear {
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
    }

    private var topBar: some View {
        HStack {
            Label("PDFBucket", systemImage: "cube.box.fill")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.15, green: 0.2, blue: 0.34))
            Spacer()
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(8)
                    .foregroundStyle(Color(red: 0.15, green: 0.2, blue: 0.34))
                    .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("Opciones")

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(8)
                    .foregroundStyle(.red)
                    .background(.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("Salir")
        }
        .padding(.leading, 78)
        .padding(.trailing, 4)
    }

    private var dropCube: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(
                    LinearGradient(
                        colors: dropTargeted ? [Color.cyan.opacity(0.38), Color.blue.opacity(0.42)] : [Color.white.opacity(0.9), Color.gray.opacity(0.18)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(dropTargeted ? Color.blue.opacity(0.9) : Color.black.opacity(0.12), style: StrokeStyle(lineWidth: 1.2, dash: [6]))
                )
                .shadow(color: Color.black.opacity(0.08), radius: 10, y: 5)

            VStack(spacing: 4) {
                Image(systemName: "cube.transparent.fill")
                    .font(.system(size: 30, weight: .semibold))
                Text("Arrastra PDF o imágenes")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Text("o haz click para añadir")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 110)
        .background(.white.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
        .onTapGesture {
            openFilePanel()
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted, perform: onDrop)
    }

    private var tasksPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Acciones")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.25, green: 0.28, blue: 0.4))

            LazyVGrid(columns: actionColumns, spacing: 8) {
                ActionTile(title: model.hasImagesInQueue ? "Crear PDF" : "Unir PDFs", icon: "link", color: .blue, isActive: selectedAction == .merge) {
                    activateAction(.merge)
                }
                ActionTile(title: "Dividir PDF", icon: "scissors", color: .orange, isActive: selectedAction == .split) {
                    activateAction(.split)
                }
                ActionTile(title: "Rotar", icon: "rotate.right.fill", color: .teal, isActive: selectedAction == .rotate) {
                    activateAction(.rotate)
                }
                ActionTile(title: "Reordenar páginas", icon: "square.grid.2x2", color: .purple, isActive: selectedAction == .reorder) {
                    activateAction(.reorder)
                }
                ActionTile(title: "Poner contraseña", icon: "lock.fill", color: .red, isActive: selectedAction == .passwordAdd) {
                    activateAction(.passwordAdd)
                }
                ActionTile(title: "Quitar contraseña", icon: "lock.open.fill", color: .orange, isActive: selectedAction == .passwordRemove) {
                    activateAction(.passwordRemove)
                }
                ActionTile(title: "Quitar páginas en blanco", icon: "rectangle.stack.badge.minus", color: .blue, isActive: selectedAction == .removeBlank) {
                    activateAction(.removeBlank)
                }
                ActionTile(title: "Adelgazar", icon: "arrow.down.forward.and.arrow.up.backward", color: .teal, isActive: selectedAction == .slim) {
                    activateAction(.slim)
                }
                ActionTile(title: "Añadir marca de agua", icon: "drop.fill", color: .pink, isActive: selectedAction == .watermark) {
                    activateAction(.watermark)
                }
                ActionTile(title: "Firmar PDF", icon: "signature", color: .brown, isActive: selectedAction == .sign) {
                    activateAction(.sign)
                }
                ActionTile(title: "Numerar páginas", icon: "number.square.fill", color: .green, isActive: selectedAction == .pageNumbers) {
                    activateAction(.pageNumbers)
                }
                ActionTile(title: "Limpiar metadatos", icon: "trash.fill", color: .indigo, isActive: selectedAction == .cleanMetadata) {
                    activateAction(.cleanMetadata)
                }
            }

            switch model.options.workMode {
            case .transform:
                if model.options.slimPDF, activeTransformPanel == .slim {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Calidad de adelgazado")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            SelectorChip(title: "screen", subtitle: "baja", icon: "iphone", color: .teal, isSelected: model.options.slimQuality == .screen) {
                                model.options.slimQuality = .screen
                            }
                            SelectorChip(title: "ebook", subtitle: "media", icon: "book.fill", color: .teal, isSelected: model.options.slimQuality == .ebook) {
                                model.options.slimQuality = .ebook
                            }
                            SelectorChip(title: "printer", subtitle: "alta", icon: "printer.fill", color: .teal, isSelected: model.options.slimQuality == .printer) {
                                model.options.slimQuality = .printer
                            }
                        }
                    }
                }

                if model.options.addWatermark, activeTransformPanel == .watermark {
                    TextField("Texto de marca de agua", text: $model.options.watermarkText)
                        .textFieldStyle(.roundedBorder)
                }

                if model.options.signPDF, activeTransformPanel == .signature {
                    signaturePanel
                }
            case .merge:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Orden para unir")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        SelectorChip(title: "Manual", subtitle: "flechas", icon: "hand.tap.fill", color: .blue, isSelected: model.options.mergeOrder == .manual) {
                            model.options.mergeOrder = .manual
                        }
                        SelectorChip(title: "Por nombre", subtitle: "A-Z", icon: "textformat.abc", color: .blue, isSelected: model.options.mergeOrder == .name) {
                            model.options.mergeOrder = .name
                        }
                    }
                }
                Text("Para orden manual usa las flechas en la lista de PDFs.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            case .split:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Modo de división")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        SelectorChip(title: "Individual", subtitle: "1 por página", icon: "square.split.2x1", color: .orange, isSelected: model.options.splitMode == .individual) {
                            model.options.splitMode = .individual
                        }
                        SelectorChip(title: "Rangos", subtitle: "1-5,6-10", icon: "list.number", color: .orange, isSelected: model.options.splitMode == .ranges) {
                            model.options.splitMode = .ranges
                        }
                        SelectorChip(title: "Extraer", subtitle: "1,3,7", icon: "scissors", color: .orange, isSelected: model.options.splitMode == .specific) {
                            model.options.splitMode = .specific
                        }
                    }
                }

                if model.options.splitMode == .ranges {
                    TextField("Rangos (ej: 1-5,6-10)", text: $model.options.splitRangesText)
                        .textFieldStyle(.roundedBorder)
                }
                if model.options.splitMode == .specific {
                    TextField("Páginas (ej: 1,3,7)", text: $model.options.splitPagesText)
                        .textFieldStyle(.roundedBorder)
                }
            case .rotate:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ángulo")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        SelectorChip(title: "90º", subtitle: "rápido", icon: "rotate.right", color: .teal, isSelected: model.options.rotateAngle == .deg90) {
                            model.options.rotateAngle = .deg90
                        }
                        SelectorChip(title: "180º", subtitle: "invertir", icon: "arrow.uturn.down", color: .teal, isSelected: model.options.rotateAngle == .deg180) {
                            model.options.rotateAngle = .deg180
                        }
                        SelectorChip(title: "270º", subtitle: "rápido", icon: "rotate.left", color: .teal, isSelected: model.options.rotateAngle == .deg270) {
                            model.options.rotateAngle = .deg270
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Aplicar a")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        SelectorChip(title: "Todo", subtitle: "documento", icon: "doc.text.fill", color: .teal, isSelected: model.options.rotateTarget == .all) {
                            model.options.rotateTarget = .all
                        }
                        SelectorChip(title: "Específicas", subtitle: "lista", icon: "list.bullet.rectangle", color: .teal, isSelected: model.options.rotateTarget == .specific) {
                            model.options.rotateTarget = .specific
                        }
                    }
                }
                if model.options.rotateTarget == .specific {
                    TextField("Páginas (ej: 1,3,7)", text: $model.options.rotatePagesText)
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
        .padding(12)
        .background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.07), radius: 10, y: 2)
    }

    private var signaturePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Firma")
                .font(.system(size: 12, weight: .bold))

            HStack(spacing: 8) {
                Button {
                    model.useStoredSignature()
                } label: {
                    Label("Usar firma anterior", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.bordered)

                Button {
                    openSignaturePanel()
                } label: {
                    Label("Cargar nueva firma", systemImage: "photo")
                }
                .buttonStyle(.borderedProminent)
            }

            if pendingSignatureData != nil {
                HStack(spacing: 8) {
                    TextField("Nombre de la firma", text: $pendingSignatureName)
                        .textFieldStyle(.roundedBorder)
                    Button("Guardar firma") {
                        guard let data = pendingSignatureData else { return }
                        model.addSignature(named: pendingSignatureName, imageData: data)
                        pendingSignatureData = nil
                        pendingSignatureName = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pendingSignatureName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Cancelar") {
                        pendingSignatureData = nil
                        pendingSignatureName = ""
                    }
                    .buttonStyle(.bordered)
                }
            }

            if model.signaturePNGData != nil {
                if let name = model.selectedSignatureName {
                    Text("Firma seleccionada: \(name)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Text("Página")
                        .font(.system(size: 11, weight: .semibold))
                    Stepper(value: $model.options.signaturePage, in: 1...model.firstPDFPageCount) {
                        Text("\(model.options.signaturePage)")
                            .font(.system(size: 11, weight: .bold))
                    }
                }

                Button {
                    if model.files.isEmpty {
                        model.appendLog("Añade un PDF para abrir la previsualización de firma")
                    } else {
                        model.showingSignatureSheet = true
                    }
                } label: {
                    Label("Previsualizar y ajustar firma", systemImage: "viewfinder")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.brown)
            } else {
                Text("No hay firma cargada")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var passwordPanel: some View {
        if model.options.workMode == .transform, activeTransformPanel == .password, model.options.passwordMode == .add {
            VStack(spacing: 8) {
                PasswordInputField(
                    title: "Nueva contraseña",
                    text: $model.options.newPassword,
                    reveal: $showNewPassword
                )
                PasswordInputField(
                    title: "Confirmar contraseña",
                    text: $model.options.confirmPassword,
                    reveal: $showConfirmPassword
                )
            }
        } else if model.options.workMode == .transform, activeTransformPanel == .password, model.options.passwordMode == .remove {
            PasswordInputField(
                title: "Contraseña actual",
                text: $model.options.currentPassword,
                reveal: $showCurrentPassword
            )
        }
    }

    private func handlePasswordToggle(addMode: Bool) {
        if addMode {
            model.toggleAddPassword()
            activeTransformPanel = model.options.passwordMode == .add ? .password : nil
        } else {
            model.toggleRemovePassword()
            activeTransformPanel = model.options.passwordMode == .remove ? .password : nil
        }
    }

    private func resetActionState() {
        model.options.workMode = .transform
        model.options.passwordMode = .none
        model.options.removeBlankPages = false
        model.options.slimPDF = false
        model.options.addWatermark = false
        model.options.signPDF = false
        model.options.addPageNumbers = false
        model.options.cleanMetadata = false
        activeTransformPanel = nil
    }

    private func activateAction(_ action: ActionKey) {
        if selectedAction == action {
            selectedAction = nil
            resetActionState()
            return
        }

        resetActionState()
        selectedAction = action

        switch action {
        case .merge:
            model.options.workMode = .merge
        case .split:
            model.options.workMode = .split
        case .rotate:
            model.options.workMode = .rotate
        case .reorder:
            if model.files.isEmpty {
                model.appendLog("Añade al menos 1 PDF para reordenar páginas")
                selectedAction = nil
            } else {
                model.showingReorderSheet = true
            }
        case .passwordAdd:
            model.options.passwordMode = .add
            activeTransformPanel = .password
        case .passwordRemove:
            model.options.passwordMode = .remove
            activeTransformPanel = .password
        case .removeBlank:
            model.options.removeBlankPages = true
        case .slim:
            model.options.slimPDF = true
            activeTransformPanel = .slim
        case .watermark:
            model.options.addWatermark = true
            activeTransformPanel = .watermark
        case .sign:
            model.options.signPDF = true
            activeTransformPanel = .signature
        case .pageNumbers:
            model.options.addPageNumbers = true
        case .cleanMetadata:
            model.options.cleanMetadata = true
        }
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("PDFs: \(model.files.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.25, green: 0.28, blue: 0.4))
                Spacer()
                Button {
                    model.files.removeAll()
                } label: {
                    Label("Vaciar", systemImage: "trash")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .foregroundStyle(Color(red: 0.7, green: 0.16, blue: 0.18))
                        .background(Color(red: 1.0, green: 0.91, blue: 0.91), in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color(red: 0.92, green: 0.66, blue: 0.68), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(model.files.isEmpty || model.isProcessing)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(model.files.enumerated()), id: \.element) { index, file in
                        HStack {
                            Image(systemName: "doc.fill")
                                .foregroundStyle(.blue)
                            Text(file.lastPathComponent)
                                .lineLimit(1)
                            Spacer()
                            if model.options.workMode == .merge && model.options.mergeOrder == .manual {
                                HStack(spacing: 4) {
                                    Button {
                                        model.moveFileUp(at: index)
                                    } label: {
                                        Image(systemName: "chevron.up")
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(index == 0)
                                    Button {
                                        model.moveFileDown(at: index)
                                    } label: {
                                        Image(systemName: "chevron.down")
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(index == model.files.count - 1)
                                }
                            }
                        }
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .padding(8)
                        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.black.opacity(0.06), lineWidth: 1)
                        )
                    }
                }
            }
            .frame(height: 106)
        }
        .padding(12)
        .background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.07), radius: 12, y: 5)
    }

    private var footerBar: some View {
        VStack(spacing: 8) {
            Text(model.outputSummary)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Spacer()
                Button {
                    model.run()
                } label: {
                    Label(model.isProcessing ? "Procesando..." : "Ejecutar", systemImage: "play.fill")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 9)
                }
                Spacer()
            }
            .buttonStyle(.bordered)
            .tint(.blue)
            .disabled(model.isProcessing)
        }
    }

    private var logsPanel: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                if model.logs.isEmpty {
                    Text("Sin eventos todavía")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(model.logs.enumerated()), id: \.offset) { _, log in
                        Text(log)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 1)
                    }
                }
            }
            .textSelection(.enabled)
            .padding(10)
        }
        .frame(height: model.logs.isEmpty ? 58 : 116)
        .background(.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.07), radius: 12, y: 5)
    }

    private func openFilePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .png, .jpeg, .heic, .tiff, .gif, .bmp]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canCreateDirectories = false

        if panel.runModal() == .OK {
            model.addFiles(panel.urls)
        }
    }

    private func openSignaturePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            guard let image = NSImage(contentsOf: url) else {
                model.appendLog("No se pudo abrir la imagen de firma")
                return
            }
            guard let pngData = image.pngData else {
                model.appendLog("No se pudo convertir la firma a PNG")
                return
            }
            pendingSignatureData = pngData
            pendingSignatureName = url.deletingPathExtension().lastPathComponent
        }
    }

    private func onDrop(_ providers: [NSItemProvider]) -> Bool {
        let lock = NSLock()
        var urls: [URL] = []
        let group = DispatchGroup()

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }

                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let itemURL = item as? URL {
                    url = itemURL
                }

                if let url {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            model.addFiles(urls)
        }

        return true
    }
}

struct SettingsSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Opciones")
                .font(.system(size: 16, weight: .semibold))

            Toggle("Usar misma carpeta que el PDF", isOn: sameFolderBinding)

            if model.outputDirectory != nil {
                Text(model.outputSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack {
                Button("Elegir carpeta") {
                    chooseOutputFolder()
                }
                .disabled(model.outputDirectory == nil)

                Spacer()

                Button("Cerrar") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 430)
    }

    private var sameFolderBinding: Binding<Bool> {
        Binding(
            get: { model.outputDirectory == nil },
            set: { isSame in
                if isSame {
                    model.outputDirectory = nil
                } else if model.outputDirectory == nil {
                    model.outputDirectory = FileManager.default.homeDirectoryForCurrentUser
                }
            }
        )
    }

    private func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            model.outputDirectory = url
        }
    }
}

struct ActionTile: View {
    let title: String
    let icon: String
    let color: Color
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(isActive ? Color.white.opacity(0.25) : color.opacity(0.14))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(isActive ? Color.white : color)
                }
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .foregroundStyle(isActive ? Color.white : Color.primary)
            }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 74, maxHeight: 74)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(
                            isActive
                            ? LinearGradient(colors: [color.opacity(0.94), color.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            : LinearGradient(colors: [Color.white.opacity(0.94), color.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(color.opacity(isActive ? 0.12 : 0.42), lineWidth: 1)
                )
                .shadow(color: color.opacity(isActive ? 0.24 : 0.08), radius: isActive ? 10 : 6, y: isActive ? 6 : 3)
        }
        .buttonStyle(.plain)
    }
}

struct SelectorChip: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56)
            .foregroundStyle(isSelected ? Color.white : color)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(
                        isSelected
                        ? LinearGradient(colors: [color.opacity(0.92), color.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        : LinearGradient(colors: [Color.white.opacity(0.94), color.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(color.opacity(isSelected ? 0.15 : 0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct PasswordInputField: View {
    let title: String
    @Binding var text: String
    @Binding var reveal: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "key.fill")
                .foregroundStyle(.secondary)
            if reveal {
                TextField(title, text: $text)
                    .textFieldStyle(.roundedBorder)
            } else {
                SecureField(title, text: $text)
                    .textFieldStyle(.roundedBorder)
            }
            Text("\(text.count)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .trailing)
            Button {
                reveal.toggle()
            } label: {
                Image(systemName: reveal ? "eye.slash.fill" : "eye.fill")
            }
            .buttonStyle(.plain)
            .help(reveal ? "Ocultar" : "Mostrar")
        }
    }
}

enum PDFProcessorError: LocalizedError {
    case cannotOpenPDF
    case incorrectPassword
    case emptyOutput
    case invalidInput(String)

    var errorDescription: String? {
        switch self {
        case .cannotOpenPDF:
            return "No se pudo abrir o guardar el PDF"
        case .incorrectPassword:
            return "Contraseña incorrecta"
        case .emptyOutput:
            return "No quedan páginas después de quitar páginas en blanco"
        case .invalidInput(let reason):
            return reason
        }
    }
}

enum PDFProcessor {
    static func createPDF(fromImages imageURLs: [URL], outputDirectory: URL?) throws -> URL {
        guard !imageURLs.isEmpty else {
            throw PDFProcessorError.invalidInput("No hay imágenes para convertir")
        }

        let doc = PDFDocument()
        for imageURL in imageURLs {
            guard let image = NSImage(contentsOf: imageURL),
                  let page = PDFPage(image: image) else {
                throw PDFProcessorError.invalidInput("No se pudo leer la imagen: \(imageURL.lastPathComponent)")
            }
            doc.insert(page, at: doc.pageCount)
        }

        if doc.pageCount == 0 {
            throw PDFProcessorError.emptyOutput
        }

        let folder = outputDirectory ?? imageURLs[0].deletingLastPathComponent()
        let outURL = folder.appendingPathComponent("images_to_pdf_\(timestamp()).pdf")
        guard doc.write(to: outURL) else {
            throw PDFProcessorError.cannotOpenPDF
        }
        return outURL
    }

    static func process(inputURL: URL, options: ProcessingOptions, outputDirectory: URL?, signatureData: Data?) throws -> URL {
        guard let source = PDFDocument(url: inputURL) else {
            throw PDFProcessorError.cannotOpenPDF
        }

        if source.isEncrypted {
            let pass = options.currentPassword
            guard source.unlock(withPassword: pass) else {
                throw PDFProcessorError.incorrectPassword
            }
        }

        guard let data = source.dataRepresentation(),
              let workingDoc = PDFDocument(data: data) else {
            throw PDFProcessorError.cannotOpenPDF
        }

        if options.removeBlankPages {
            removeBlankPages(in: workingDoc)
        }

        if workingDoc.pageCount == 0 {
            throw PDFProcessorError.emptyOutput
        }

        let signatureImage: CGImage?
        if options.signPDF,
           let signatureData,
           let nsImage = NSImage(data: signatureData) {
            signatureImage = nsImage.cgImageForPDF
        } else {
            signatureImage = nil
        }

        let finalDoc: PDFDocument
        if options.slimPDF || options.addPageNumbers || options.addWatermark || (options.signPDF && signatureImage != nil) {
            finalDoc = try renderDocument(from: workingDoc, options: options, signatureImage: signatureImage)
        } else {
            finalDoc = workingDoc
        }

        if options.cleanMetadata {
            finalDoc.documentAttributes = [:]
        }

        let outputURL = makeOutputURL(for: inputURL, outputDirectory: outputDirectory)

        var writeOptions: [PDFDocumentWriteOption: Any] = [:]
        if options.passwordMode == .add {
            writeOptions[.userPasswordOption] = options.newPassword
            writeOptions[.ownerPasswordOption] = options.newPassword
        }

        let ok: Bool
        if writeOptions.isEmpty {
            ok = finalDoc.write(to: outputURL)
        } else {
            ok = finalDoc.write(to: outputURL, withOptions: writeOptions)
        }

        guard ok else {
            throw PDFProcessorError.cannotOpenPDF
        }

        return outputURL
    }

    static func merge(inputURLs: [URL], outputDirectory: URL?) throws -> URL {
        guard !inputURLs.isEmpty else {
            throw PDFProcessorError.invalidInput("No hay archivos para crear el PDF")
        }

        let merged = PDFDocument()
        for url in inputURLs {
            let ext = url.pathExtension.lowercased()
            if ext == "pdf" {
                guard let doc = PDFDocument(url: url) else {
                    throw PDFProcessorError.cannotOpenPDF
                }
                for index in 0..<doc.pageCount {
                    guard let page = doc.page(at: index),
                          let copied = clonePage(page) else { continue }
                    merged.insert(copied, at: merged.pageCount)
                }
            } else if isImageURL(url) {
                guard let image = NSImage(contentsOf: url),
                      let page = PDFPage(image: image) else {
                    throw PDFProcessorError.invalidInput("No se pudo leer la imagen: \(url.lastPathComponent)")
                }
                merged.insert(page, at: merged.pageCount)
            } else {
                throw PDFProcessorError.invalidInput("Tipo de archivo no soportado: \(url.lastPathComponent)")
            }
        }

        if merged.pageCount == 0 {
            throw PDFProcessorError.emptyOutput
        }

        let hasImages = inputURLs.contains { isImageURL($0) }
        let outURL = makeBatchOutputURL(prefix: hasImages ? "created_pdf" : "merged", outputDirectory: outputDirectory)
        guard merged.write(to: outURL) else {
            throw PDFProcessorError.cannotOpenPDF
        }
        return outURL
    }

    static func split(
        inputURL: URL,
        mode: ProcessingOptions.SplitMode,
        rangesText: String,
        pagesText: String,
        outputDirectory: URL?
    ) throws -> [URL] {
        guard let doc = PDFDocument(url: inputURL) else {
            throw PDFProcessorError.cannotOpenPDF
        }
        let pageCount = doc.pageCount
        guard pageCount > 0 else {
            throw PDFProcessorError.emptyOutput
        }

        let folder = outputDirectory ?? inputURL.deletingLastPathComponent()
        let base = inputURL.deletingPathExtension().lastPathComponent
        let stamp = timestamp()
        var outputURLs: [URL] = []

        switch mode {
        case .individual:
            for idx in 0..<pageCount {
                guard let page = doc.page(at: idx), let copy = clonePage(page) else { continue }
                let outDoc = PDFDocument()
                outDoc.insert(copy, at: 0)
                let out = folder.appendingPathComponent("\(base)_p\(idx + 1)_\(stamp).pdf")
                guard outDoc.write(to: out) else { throw PDFProcessorError.cannotOpenPDF }
                outputURLs.append(out)
            }
        case .ranges:
            let ranges = try parseRanges(text: rangesText, pageCount: pageCount)
            for (rIndex, range) in ranges.enumerated() {
                let outDoc = PDFDocument()
                for pageNumber in range {
                    guard let page = doc.page(at: pageNumber - 1), let copy = clonePage(page) else { continue }
                    outDoc.insert(copy, at: outDoc.pageCount)
                }
                let out = folder.appendingPathComponent("\(base)_range\(rIndex + 1)_\(stamp).pdf")
                guard outDoc.write(to: out) else { throw PDFProcessorError.cannotOpenPDF }
                outputURLs.append(out)
            }
        case .specific:
            let pages = try parsePageList(text: pagesText, pageCount: pageCount)
            let outDoc = PDFDocument()
            for pageNumber in pages {
                guard let page = doc.page(at: pageNumber - 1), let copy = clonePage(page) else { continue }
                outDoc.insert(copy, at: outDoc.pageCount)
            }
            if outDoc.pageCount == 0 {
                throw PDFProcessorError.emptyOutput
            }
            let out = folder.appendingPathComponent("\(base)_extract_\(stamp).pdf")
            guard outDoc.write(to: out) else { throw PDFProcessorError.cannotOpenPDF }
            outputURLs.append(out)
        }

        return outputURLs
    }

    static func rotate(
        inputURL: URL,
        target: ProcessingOptions.RotateTarget,
        pagesText: String,
        angle: Int,
        outputDirectory: URL?
    ) throws -> URL {
        guard let source = PDFDocument(url: inputURL),
              let data = source.dataRepresentation(),
              let doc = PDFDocument(data: data) else {
            throw PDFProcessorError.cannotOpenPDF
        }
        guard doc.pageCount > 0 else {
            throw PDFProcessorError.emptyOutput
        }

        let indices: [Int]
        if target == .all {
            indices = Array(1...doc.pageCount)
        } else {
            indices = try parsePageList(text: pagesText, pageCount: doc.pageCount)
        }

        for pageNumber in indices {
            guard let page = doc.page(at: pageNumber - 1) else { continue }
            let newRotation = (page.rotation + angle) % 360
            page.rotation = newRotation
        }

        let out = makeDerivedOutputURL(for: inputURL, suffix: "rotated", outputDirectory: outputDirectory)
        guard doc.write(to: out) else {
            throw PDFProcessorError.cannotOpenPDF
        }
        return out
    }

    static func reorderPages(
        inputURL: URL,
        order: [Int],
        outputDirectory: URL?
    ) throws -> URL {
        guard let source = PDFDocument(url: inputURL) else {
            throw PDFProcessorError.cannotOpenPDF
        }

        let outDoc = PDFDocument()
        for pageNumber in order {
            guard pageNumber > 0,
                  pageNumber <= source.pageCount,
                  let page = source.page(at: pageNumber - 1),
                  let copy = clonePage(page) else { continue }
            outDoc.insert(copy, at: outDoc.pageCount)
        }

        if outDoc.pageCount == 0 {
            throw PDFProcessorError.emptyOutput
        }

        let out = makeDerivedOutputURL(for: inputURL, suffix: "reordered", outputDirectory: outputDirectory)
        guard outDoc.write(to: out) else {
            throw PDFProcessorError.cannotOpenPDF
        }
        return out
    }

    private static func makeOutputURL(for inputURL: URL, outputDirectory: URL?) -> URL {
        let folder = outputDirectory ?? inputURL.deletingLastPathComponent()
        let base = inputURL.deletingPathExtension().lastPathComponent
        let stamp = timestamp()
        return folder.appendingPathComponent("\(base)_processed_\(stamp).pdf")
    }

    private static func makeDerivedOutputURL(for inputURL: URL, suffix: String, outputDirectory: URL?) -> URL {
        let folder = outputDirectory ?? inputURL.deletingLastPathComponent()
        let base = inputURL.deletingPathExtension().lastPathComponent
        return folder.appendingPathComponent("\(base)_\(suffix)_\(timestamp()).pdf")
    }

    private static func makeBatchOutputURL(prefix: String, outputDirectory: URL?) -> URL {
        let folder = outputDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        return folder.appendingPathComponent("\(prefix)_\(timestamp()).pdf")
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
    }

    private static func clonePage(_ page: PDFPage) -> PDFPage? {
        page.copy() as? PDFPage
    }

    private static func parsePageList(text: String, pageCount: Int) throws -> [Int] {
        let raw = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let numbers = raw.compactMap { Int($0) }
        let unique = Array(NSOrderedSet(array: numbers)) as? [Int] ?? []
        let filtered = unique.filter { $0 >= 1 && $0 <= pageCount }
        if filtered.isEmpty {
            throw PDFProcessorError.invalidInput("No hay páginas válidas en la entrada")
        }
        return filtered
    }

    private static func parseRanges(text: String, pageCount: Int) throws -> [ClosedRange<Int>] {
        let chunks = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var ranges: [ClosedRange<Int>] = []
        for chunk in chunks where !chunk.isEmpty {
            if chunk.contains("-") {
                let parts = chunk.split(separator: "-").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count == 2,
                      let lower = Int(parts[0]),
                      let upper = Int(parts[1]) else {
                    throw PDFProcessorError.invalidInput("Rango inválido: \(chunk)")
                }
                let safeLower = max(1, lower)
                let safeUpper = min(pageCount, upper)
                guard safeLower <= safeUpper else {
                    throw PDFProcessorError.invalidInput("Rango fuera de límites: \(chunk)")
                }
                ranges.append(safeLower...safeUpper)
            } else {
                guard let page = Int(chunk), page >= 1, page <= pageCount else {
                    throw PDFProcessorError.invalidInput("Página inválida en rangos: \(chunk)")
                }
                ranges.append(page...page)
            }
        }
        if ranges.isEmpty {
            throw PDFProcessorError.invalidInput("No hay rangos válidos")
        }
        return ranges
    }

    private static func isImageURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "heic", "tiff", "tif", "bmp", "gif"].contains(ext)
    }

    private static func removeBlankPages(in doc: PDFDocument) {
        for idx in Array(0..<doc.pageCount).reversed() {
            guard let page = doc.page(at: idx) else { continue }
            if isLikelyBlank(page) {
                doc.removePage(at: idx)
            }
        }
    }

    private static func isLikelyBlank(_ page: PDFPage) -> Bool {
        if let text = page.string,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }

        let image = page.thumbnail(of: NSSize(width: 96, height: 96), for: .mediaBox)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return false
        }

        let width = bitmap.pixelsWide
        let height = bitmap.pixelsHigh
        if width == 0 || height == 0 {
            return true
        }

        var darkPixels = 0
        var samples = 0

        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 2) {
                samples += 1
                guard let c = bitmap.colorAt(x: x, y: y) else { continue }
                let brightness = (c.redComponent + c.greenComponent + c.blueComponent) / 3.0
                if brightness < 0.97 {
                    darkPixels += 1
                }
            }
        }

        let ratio = Double(darkPixels) / Double(max(1, samples))
        return ratio < 0.003
    }

    private static func renderDocument(from source: PDFDocument, options: ProcessingOptions, signatureImage: CGImage?) throws -> PDFDocument {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw PDFProcessorError.cannotOpenPDF
        }
        let signaturePage = min(max(1, options.signaturePage), max(1, source.pageCount))

        for index in 0..<source.pageCount {
            guard let page = source.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            ctx.beginPDFPage([kCGPDFContextMediaBox as String: box] as CFDictionary)
            ctx.saveGState()
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(box)

            if options.slimPDF, let raster = rasterizedImage(from: page, dpi: options.slimQuality.dpi) {
                ctx.interpolationQuality = .high
                ctx.draw(raster, in: box)
            } else {
                page.draw(with: .mediaBox, to: ctx)
            }

            if options.addPageNumbers {
                drawPageNumber(in: ctx, box: box, pageNumber: index + 1)
            }
            if options.addWatermark {
                drawWatermark(in: ctx, box: box, text: options.watermarkText)
            }
            if options.signPDF,
               let signatureImage,
               (index + 1) == signaturePage {
                drawSignature(
                    in: ctx,
                    box: box,
                    signatureImage: signatureImage,
                    centerX: options.signatureCenterX,
                    centerY: options.signatureCenterY,
                    scale: options.signatureScale,
                    opacity: options.signatureOpacity,
                    intensity: options.signatureIntensity,
                    tintColor: options.signatureNSColor
                )
            }

            ctx.restoreGState()
            ctx.endPDFPage()
        }

        ctx.closePDF()

        guard let rendered = PDFDocument(data: data as Data) else {
            throw PDFProcessorError.cannotOpenPDF
        }

        return rendered
    }

    private static func rasterizedImage(from page: PDFPage, dpi: Double) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let width = max(1, Int(bounds.width * dpi / 72.0))
        let height = max(1, Int(bounds.height * dpi / 72.0))

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        bitmap.setFillColor(NSColor.white.cgColor)
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        bitmap.scaleBy(x: CGFloat(width) / bounds.width, y: CGFloat(height) / bounds.height)
        page.draw(with: .mediaBox, to: bitmap)

        return bitmap.makeImage()
    }

    private static func drawPageNumber(in context: CGContext, box: CGRect, pageNumber: Int) {
        let nsContext = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsContext

        let text = "Página \(pageNumber)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.black.withAlphaComponent(0.7)
        ]

        let size = text.size(withAttributes: attrs)
        let point = CGPoint(x: box.midX - size.width / 2, y: max(12, box.minY + 8))
        text.draw(at: point, withAttributes: attrs)

        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawWatermark(in context: CGContext, box: CGRect, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return
        }

        let nsContext = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsContext

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: min(box.width, box.height) * 0.075),
            .foregroundColor: NSColor.gray.withAlphaComponent(0.22)
        ]

        context.saveGState()
        context.translateBy(x: box.midX, y: box.midY)
        context.rotate(by: -.pi / 4)

        let size = trimmed.size(withAttributes: attrs)
        let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        trimmed.draw(in: rect, withAttributes: attrs)

        context.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawSignature(
        in context: CGContext,
        box: CGRect,
        signatureImage: CGImage,
        centerX: Double,
        centerY: Double,
        scale: Double,
        opacity: Double,
        intensity: Double,
        tintColor: NSColor
    ) {
        let safeScale = max(0.05, min(0.8, scale))
        let safeX = max(0.05, min(0.95, centerX))
        let safeY = max(0.05, min(0.95, centerY))
        let safeOpacity = max(0.1, min(1.0, opacity))
        let safeIntensity = max(0.4, min(1.8, intensity))

        let targetWidth = box.width * safeScale
        let aspect = CGFloat(signatureImage.height) / CGFloat(max(1, signatureImage.width))
        let targetHeight = targetWidth * aspect
        let center = CGPoint(x: box.minX + CGFloat(safeX) * box.width, y: box.minY + CGFloat(safeY) * box.height)
        let rect = CGRect(
            x: center.x - targetWidth / 2,
            y: center.y - targetHeight / 2,
            width: targetWidth,
            height: targetHeight
        )

        context.saveGState()
        context.setAlpha(CGFloat(safeOpacity * min(1.0, safeIntensity)))
        context.draw(signatureImage, in: rect)

        if safeIntensity > 1.0 {
            context.setAlpha(CGFloat(safeOpacity * min(1.0, safeIntensity - 1.0)))
            context.draw(signatureImage, in: rect)
        }

        context.setBlendMode(.sourceAtop)
        context.setFillColor(tintColor.cgColor)
        context.fill(rect)
        context.restoreGState()
    }
}

private struct ReorderPageItem: Identifiable {
    let id = UUID()
    let originalPageNumber: Int
    let thumbnail: NSImage
}

struct PageReorderSheet: View {
    let inputURL: URL
    let outputDirectory: URL?
    let onLog: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var items: [ReorderPageItem] = []
    @State private var draggedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reordenar páginas")
                .font(.system(size: 18, weight: .bold))
            Text(inputURL.lastPathComponent)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(items) { item in
                        HStack(spacing: 10) {
                            Image(nsImage: item.thumbnail)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 42, height: 56)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 4))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(Color.black.opacity(0.1), lineWidth: 1)
                                )
                            Text("Página \(item.originalPageNumber)")
                            Spacer()
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(draggedID == item.id ? Color.blue.opacity(0.55) : Color.black.opacity(0.08), lineWidth: 1)
                        )
                        .onDrag {
                            draggedID = item.id
                            return NSItemProvider(object: item.id.uuidString as NSString)
                        }
                        .onDrop(of: [.text], delegate: PageReorderDropDelegate(item: item, items: $items, draggedID: $draggedID))
                    }
                }
            }
            .frame(minHeight: 320)

            HStack {
                Button("Cancelar") {
                    dismiss()
                }
                Spacer()
                Button("Guardar orden") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 520, height: 520)
        .onAppear(perform: loadPages)
    }

    private func loadPages() {
        guard let doc = PDFDocument(url: inputURL) else { return }
        var loaded: [ReorderPageItem] = []
        for idx in 0..<doc.pageCount {
            guard let page = doc.page(at: idx) else { continue }
            let thumb = page.thumbnail(of: NSSize(width: 100, height: 140), for: .mediaBox)
            loaded.append(ReorderPageItem(originalPageNumber: idx + 1, thumbnail: thumb))
        }
        items = loaded
    }

    private func save() {
        do {
            let order = items.map(\.originalPageNumber)
            let outURL = try PDFProcessor.reorderPages(inputURL: inputURL, order: order, outputDirectory: outputDirectory)
            onLog("Reordenado guardado: \(outURL.path)")
            dismiss()
        } catch {
            onLog("ERROR al reordenar: \(error.localizedDescription)")
        }
    }
}

private struct PageReorderDropDelegate: DropDelegate {
    let item: ReorderPageItem
    @Binding var items: [ReorderPageItem]
    @Binding var draggedID: UUID?

    func performDrop(info: DropInfo) -> Bool {
        draggedID = nil
        return true
    }

    func dropEntered(info: DropInfo) {
        guard let draggedID,
              let fromIndex = items.firstIndex(where: { $0.id == draggedID }),
              let toIndex = items.firstIndex(where: { $0.id == item.id }),
              fromIndex != toIndex else {
            return
        }
        withAnimation {
            let moved = items.remove(at: fromIndex)
            items.insert(moved, at: toIndex)
        }
    }
}

struct SignaturePlacementSheet: View {
    let inputURL: URL
    let signatureImage: NSImage
    @Binding var scale: Double
    @Binding var centerX: Double
    @Binding var centerY: Double
    @Binding var opacity: Double
    @Binding var intensity: Double
    @Binding var inkColor: Color
    @Binding var pageNumber: Int
    let maxPageCount: Int

    @Environment(\.dismiss) private var dismiss
    @State private var previewImage: NSImage?
    @State private var previewZoom: Double = 1.0
    @State private var previewOffset: CGSize = .zero
    @State private var previewDragStart: CGSize = .zero

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Firma: posición y tamaño")
                .font(.system(size: 18, weight: .bold))
            Text(inputURL.lastPathComponent)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.black.opacity(0.1), lineWidth: 1)
                        )

                    ZStack {
                        if let previewImage {
                            Image(nsImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: geo.size.width - 16, maxHeight: geo.size.height - 16)
                        } else {
                            Text("No se pudo cargar previsualización")
                                .foregroundStyle(.secondary)
                        }

                        SignatureOverlay(
                            signatureImage: signatureImage,
                            scale: $scale,
                            centerX: $centerX,
                            centerY: $centerY,
                            opacity: $opacity,
                            intensity: $intensity,
                            inkColor: $inkColor
                        )
                        .frame(width: geo.size.width - 16, height: geo.size.height - 16)
                    }
                    .scaleEffect(previewZoom)
                    .offset(previewOffset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                guard previewZoom > 1.0 else { return }
                                previewOffset = CGSize(
                                    width: previewDragStart.width + value.translation.width,
                                    height: previewDragStart.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                previewDragStart = previewOffset
                            }
                    )
                }
                .clipped()
            }
            .frame(height: 360)

            HStack(spacing: 10) {
                Text("Página de firma")
                    .font(.system(size: 11, weight: .semibold))
                Stepper(value: $pageNumber, in: 1...max(1, maxPageCount)) {
                    Text("\(pageNumber)")
                        .font(.system(size: 11, weight: .bold))
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tamaño")
                        .font(.system(size: 11, weight: .semibold))
                    Slider(value: $scale, in: 0.08...0.55)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Transparencia")
                        .font(.system(size: 11, weight: .semibold))
                    Slider(value: $opacity, in: 0.2...1.0)
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Zoom previsualización")
                        .font(.system(size: 11, weight: .semibold))
                    Slider(value: $previewZoom, in: 0.7...2.2)
                        .onChange(of: previewZoom) { newValue in
                            if newValue <= 1.0 {
                                previewOffset = .zero
                                previewDragStart = .zero
                            }
                        }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Contraste / trazo")
                        .font(.system(size: 11, weight: .semibold))
                    Slider(value: $intensity, in: 0.4...1.8)
                }
            }

            HStack(spacing: 12) {
                Text("Color de firma")
                    .font(.system(size: 11, weight: .semibold))
                ColorPicker("", selection: $inkColor, supportsOpacity: false)
                    .labelsHidden()
            }

            HStack {
                Button("Cerrar") {
                    dismiss()
                }
                Spacer()
                Text("Arrastra la firma para colocarla")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 620, height: 620)
        .onAppear {
            loadPreview()
        }
        .onChange(of: pageNumber) { _ in
            loadPreview()
        }
    }

    private func loadPreview() {
        guard let doc = PDFDocument(url: inputURL),
              let page = doc.page(at: max(0, min(doc.pageCount - 1, pageNumber - 1))) else {
            previewImage = nil
            return
        }
        previewImage = page.thumbnail(of: NSSize(width: 900, height: 1200), for: .mediaBox)
    }
}

struct SignatureLibrarySheet: View {
    let signatures: [StoredSignature]
    let previewForSignature: (StoredSignature) -> NSImage?
    let onDelete: (StoredSignature) -> Void
    let onSelect: (StoredSignature) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var signaturePendingDelete: StoredSignature?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Firmas guardadas")
                .font(.system(size: 18, weight: .bold))

            if signatures.isEmpty {
                Text("No hay firmas guardadas")
                    .foregroundStyle(.secondary)
            } else {
                List(signatures, id: \.id) { signature in
                    HStack {
                        Button {
                            onSelect(signature)
                            dismiss()
                        } label: {
                            HStack {
                                Group {
                                    if let preview = previewForSignature(signature) {
                                        Image(nsImage: preview)
                                            .resizable()
                                            .scaledToFit()
                                    } else {
                                        Image(systemName: "signature")
                                            .resizable()
                                            .scaledToFit()
                                            .foregroundStyle(.secondary)
                                            .padding(8)
                                    }
                                }
                                .frame(width: 56, height: 40)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.black.opacity(0.08), lineWidth: 1)
                                )
                                VStack(alignment: .leading) {
                                    Text(signature.name)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(signature.createdAt.formatted(date: .numeric, time: .shortened))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        Button(role: .destructive) {
                            signaturePendingDelete = signature
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(minHeight: 240)
            }

            HStack {
                Spacer()
                Button("Cerrar") {
                    dismiss()
                }
            }
        }
        .padding(18)
        .frame(width: 420, height: 380)
        .alert(
            "Eliminar firma",
            isPresented: Binding(
                get: { signaturePendingDelete != nil },
                set: { if !$0 { signaturePendingDelete = nil } }
            ),
            presenting: signaturePendingDelete
        ) { signature in
            Button("Cancelar", role: .cancel) {}
            Button("Eliminar", role: .destructive) {
                onDelete(signature)
            }
        } message: { signature in
            Text("¿Seguro que quieres eliminar la firma '\(signature.name)'?")
        }
    }
}

private struct SignatureOverlay: View {
    let signatureImage: NSImage
    @Binding var scale: Double
    @Binding var centerX: Double
    @Binding var centerY: Double
    @Binding var opacity: Double
    @Binding var intensity: Double
    @Binding var inkColor: Color

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width * max(0.08, min(0.55, scale))
            let aspect = signatureImage.size.height / max(1, signatureImage.size.width)
            let height = width * aspect
            let px = CGFloat(centerX) * geo.size.width
            let py = CGFloat(centerY) * geo.size.height

            ZStack {
                Image(nsImage: signatureImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: width, height: height)
                    .opacity(opacity * min(1.0, intensity))
                    .colorMultiply(inkColor)
                if intensity > 1.0 {
                    Image(nsImage: signatureImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: width, height: height)
                        .opacity(opacity * min(1.0, intensity - 1.0))
                        .colorMultiply(inkColor)
                }
            }
            .position(x: px, y: geo.size.height - py)
            .shadow(color: Color.black.opacity(0.2), radius: 4, y: 2)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let clampedX = min(max(0.05, value.location.x / geo.size.width), 0.95)
                        let clampedY = min(max(0.05, (geo.size.height - value.location.y) / geo.size.height), 0.95)
                        centerX = clampedX
                        centerY = clampedY
                    }
            )
        }
    }
}

private extension NSImage {
    var pngData: Data? {
        guard let tiffData = tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }

    var cgImageForPDF: CGImage? {
        var rect = CGRect(origin: .zero, size: size)
        return cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
