import SwiftUI

/// The open-source software and models Nativity is built on, with who made each and under which licence. Reached from the
/// footer of Settings. Keep this in step with what the app ships and what its packs contain.
struct LicenseEntry: Identifiable {
    enum Kind { case mit, apache2, ccBy4 }
    let name: String
    let role: String
    let author: String
    let kind: Kind
    /// The name that goes on the copyright line of an MIT notice.
    var holder: String? = nil
    var link: String? = nil
    var id: String { name }

    var kindName: String {
        switch kind {
        case .mit: "MIT licence"
        case .apache2: "Apache licence 2.0"
        case .ccBy4: "CC BY 4.0"
        }
    }
}

enum LicenseCatalog {
    struct Group: Identifiable { let title: String; let entries: [LicenseEntry]; var id: String { title } }

    static let groups: [Group] = [
        Group(title: "Speech to text", entries: [
            LicenseEntry(name: "IndicConformer", role: "The accurate offline speech models for the scheduled languages.",
                         author: "AI4Bharat. ONNX conversions by OpenVoiceOS and yashwork-byte.", kind: .mit, holder: "AI4Bharat",
                         link: "https://huggingface.co/ai4bharat/indic-conformer-600m-multilingual"),
            LicenseEntry(name: "SraVaani 1.0", role: "The offline speech model for 45 more languages and dialects.",
                         author: "ARTPARK, Indian Institute of Science.", kind: .mit, holder: "ARTPARK-IISc",
                         link: "https://huggingface.co/ARTPARK-IISc/SraVaani-1.0"),
            LicenseEntry(name: "Shruti", role: "The small offline speech models.",
                         author: "Udgam Labs.", kind: .apache2, link: "https://huggingface.co/udgamlabs/Shruti"),
            LicenseEntry(name: "Cactus runtime", role: "Runs the Shruti models on the \(Platform.device).",
                         author: "Cactus Compute.", kind: .apache2, link: "https://huggingface.co/Cactus-Compute/cactus"),
            LicenseEntry(name: "ONNX Runtime", role: "Runs the speech and translation models.",
                         author: "Microsoft.", kind: .mit, holder: "Microsoft Corporation", link: "https://github.com/microsoft/onnxruntime"),
        ]),
        Group(title: "Translation", entries: [
            LicenseEntry(name: "IndicTrans2", role: "Translation between Indian languages and English. The models are int8 ONNX conversions by hari31416.",
                         author: "AI4Bharat.", kind: .mit, holder: "AI4Bharat", link: "https://github.com/AI4Bharat/IndicTrans2"),
            LicenseEntry(name: "IndicTransToolkit", role: "How text is prepared for the translation models. Ported to Swift.",
                         author: "Varun Gumma and contributors.", kind: .mit, holder: "Varun Gumma", link: "https://github.com/VarunGumma/IndicTransToolkit"),
            LicenseEntry(name: "Indic NLP Library", role: "Normalising and converting between Indian scripts. Ported to Swift.",
                         author: "Anoop Kunchukuttan.", kind: .mit, holder: "2013-present Anoop Kunchukuttan",
                         link: "https://github.com/anoopkunchukuttan/indic_nlp_library"),
            LicenseEntry(name: "SacreMoses", role: "Splitting and joining English text for the translation models. Ported to Swift.",
                         author: "alvations and contributors, after the Moses tools.", kind: .mit, holder: "2020 alvations",
                         link: "https://github.com/hplt-project/sacremoses"),
        ]),
        Group(title: "Speaker separation", entries: [
            LicenseEntry(name: "WeSpeaker", role: "Tells voices apart. Credit: the speaker embedding model is WeSpeaker, converted to Core ML by FluidInference, used under CC BY 4.0.",
                         author: "WeSpeaker authors.", kind: .ccBy4, link: "https://github.com/wenet-e2e/wespeaker"),
            LicenseEntry(name: "pyannote segmentation", role: "Finds where each person speaks.",
                         author: "Hervé Bredin and contributors.", kind: .mit, holder: "CNRS",
                         link: "https://huggingface.co/pyannote/segmentation-3.0"),
            LicenseEntry(name: "FluidAudio models", role: "The Core ML versions of the two models above.",
                         author: "FluidInference.", kind: .apache2, link: "https://github.com/FluidInference/FluidAudio"),
        ]),
        Group(title: "Icons", entries: [
            LicenseEntry(name: "Hugeicons", role: "The icons on the Mac, from the free stroke rounded set.",
                         author: "Hugeicons.", kind: .mit, holder: "Hugeicons", link: "https://hugeicons.com"),
        ]),
        Group(title: "English dictation", entries: [
            LicenseEntry(name: "Parakeet TDT 0.6B v2", role: "Reads English speech. Credit: the model is NVIDIA's Parakeet TDT 0.6B v2, used under CC BY 4.0, in the GGUF form published by the Handy project.",
                         author: "NVIDIA.", kind: .ccBy4, link: "https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2"),
            LicenseEntry(name: "transcribe.cpp", role: "The open engine that runs the English model on the Mac's GPU. From the Handy project.",
                         author: "The transcribe.cpp authors.", kind: .mit, holder: "2026 The transcribe.cpp authors",
                         link: "https://github.com/handy-computer/transcribe.cpp"),
        ]),
        Group(title: "Voice detection", entries: [
            LicenseEntry(name: "Silero VAD", role: "Tells speech from other sounds, so the Indian-language models are not made to read a ringing phone or a knock.",
                         author: "Silero Team. GGUF version by the Handy project.", kind: .mit, holder: "2020-present Silero Team",
                         link: "https://github.com/snakers4/silero-vad"),
        ]),
        Group(title: "Look and feel", entries: [
            LicenseEntry(name: "Kubai Icons", role: "The animated icons.",
                         author: "Kubai087 and the Kubai Icons contributors.", kind: .mit, holder: "2026 Kubai087 and the Kubai Icons contributors",
                         link: "https://icons.kubai.design"),
            LicenseEntry(name: "Voice Glow and Border Beam", role: "The thin gradient visualizer and its mic button.",
                         author: "Jakub Antalik.", kind: .mit, holder: "2026 Jakub Antalik", link: "https://github.com/Jakubantalik/Libraries.dev"),
        ]),
    ]
}

struct LicensesPage: View {
    var body: some View {
        #if os(macOS)
        NvPage(title: "Open-source licences") {
            Text("Nativity runs on the work of many people who shared their software and models openly. Thank you.")
                .font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.horizontal, 4)
            ForEach(LicenseCatalog.groups) { group in
                NvSection(title: group.title) {
                    ForEach(Array(group.entries.enumerated()), id: \.element.id) { i, entry in
                        if i > 0 { NvDivider(inset: 16) }
                        PushLink { LicenseDetail(entry: entry) } label: { NvLinkRow(title: entry.name, value: entry.kindName) }
                    }
                }
            }
        }
        #else
        PlatformList {
            Section {
Group {
                Text("Nativity runs on the work of many people who shared their software and models openly. Thank you.")
                    .font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
            }.glassRows()
}
            ForEach(LicenseCatalog.groups) { group in
                Section {
                    ForEach(group.entries) { entry in
                        PushLink { LicenseDetail(entry: entry) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name).font(.nv(size: 16, weight: .semibold)).foregroundStyle(Color.nvInk)
                                Text(entry.kindName).font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                            }
                        }
                    }
                } header: { Text(group.title).nvHeader() }
            }
        }
        .settingsListStyle()
        .macPage("Open-source licences")
        #endif
    }
}

struct LicenseDetail: View {
    let entry: LicenseEntry

    var body: some View {
        #if os(macOS)
        NvPage(title: entry.name, subtitle: entry.kindName) {
            NvSection {
                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.role).font(.nv(size: 14)).foregroundStyle(Color.nvInk)
                    Text("By \(entry.author)").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                    if let link = entry.link, let url = URL(string: link) { Link(link, destination: url).font(.nv(size: 13)) }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            NvSection(title: entry.kindName) {
                Text(licenseText).font(.nv(size: 11, design: .monospaced)).foregroundStyle(Color.nvMuted).textSelection(.enabled)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        #else
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(entry.role).font(.nv(size: 16)).foregroundStyle(Color.nvInk)
                Text("By \(entry.author)").font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
                if let link = entry.link, let url = URL(string: link) {
                    Link(link, destination: url).font(.nv(size: 14))
                }
                Divider()
                Text(entry.kindName).font(.nv(size: 15, weight: .semibold)).foregroundStyle(Color.nvInk)
                Text(licenseText).font(.nv(size: 12, design: .monospaced)).foregroundStyle(Color.nvMuted).textSelection(.enabled)
            }
            .padding(20)
            .frame(maxWidth: Platform.contentWidth, alignment: .leading).frame(maxWidth: .infinity)
        }
        .macPage(entry.name)
        #endif
    }

    private var licenseText: String {
        switch entry.kind {
        case .mit:
            return """
            MIT License

            Copyright (c) \(entry.holder ?? entry.author)

            Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

            The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

            THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
            """
        case .apache2:
            if let url = Bundle.main.url(forResource: "Apache-2.0", withExtension: "txt"), let text = try? String(contentsOf: url, encoding: .utf8) { return text }
            return "Apache License, Version 2.0. The full text is at https://www.apache.org/licenses/LICENSE-2.0"
        case .ccBy4:
            return """
            Creative Commons Attribution 4.0 International (CC BY 4.0)

            This work is used under the Creative Commons Attribution 4.0 International licence. You may share and adapt it for any purpose, even commercially, as long as you give appropriate credit, link to the licence, and say if changes were made.

            Credit: WeSpeaker speaker embeddings, converted to Core ML by FluidInference. The conversion is a change to the original.

            Full licence: https://creativecommons.org/licenses/by/4.0/legalcode
            """
        }
    }
}
