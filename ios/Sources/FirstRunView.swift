/* First run — the phone has the camera, so onboarding is a viewfinder, not a
   form. One photo and you're dressed. */

import SwiftUI
import PhotosUI
import UIKit

struct FirstRunView: View {
    @EnvironmentObject var store: Store
    @State private var showCamera = false
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        ZStack {
            Color(light: 0x141210, dark: 0x141210).ignoresSafeArea()

            // framing guides — kept clear of the header copy above and shutter below
            GeometryReader { geo in
                let inset = CGRect(x: 46, y: 230, width: geo.size.width - 92, height: geo.size.height - 560)
                Path { p in
                    let l = inset.minX, r = inset.maxX, t = inset.minY, b = inset.maxY, c: CGFloat = 34
                    p.move(to: CGPoint(x: l, y: t + c)); p.addLine(to: CGPoint(x: l, y: t)); p.addLine(to: CGPoint(x: l + c, y: t))
                    p.move(to: CGPoint(x: r - c, y: t)); p.addLine(to: CGPoint(x: r, y: t)); p.addLine(to: CGPoint(x: r, y: t + c))
                    p.move(to: CGPoint(x: l, y: b - c)); p.addLine(to: CGPoint(x: l, y: b)); p.addLine(to: CGPoint(x: l + c, y: b))
                    p.move(to: CGPoint(x: r - c, y: b)); p.addLine(to: CGPoint(x: r, y: b)); p.addLine(to: CGPoint(x: r, y: b - c))
                }
                .stroke(.white.opacity(0.9), lineWidth: 2.5)
                Rectangle()
                    .fill(.white.opacity(0.28))
                    .frame(width: 1)
                    .frame(height: inset.height)
                    .position(x: geo.size.width / 2, y: inset.midY)
            }

            VStack {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 9) {
                        Text("F")
                            .font(.system(size: 18, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(T.tint)
                        Text("FITCHECK")
                            .font(.system(size: 17, weight: .black))
                            .tracking(0.5)
                            .foregroundStyle(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
                    }
                    .padding(.bottom, 8)
                    Text("Let's get you in the mirror.")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Full length, front on, arms off your sides. Prop the phone or hand it to someone.")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 16)

                Spacer()

                VStack(spacing: 14) {
                    Button { showCamera = true } label: {
                        ZStack {
                            Circle().strokeBorder(Color(light: 0xf2f0ea, dark: 0xf2f0ea), lineWidth: 4)
                                .frame(width: 74, height: 74)
                            Circle().fill(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
                                .frame(width: 56, height: 56)
                        }
                    }
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Text("or choose from Photos")
                            .font(.system(size: 16))
                            .foregroundStyle(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
                            .underline()
                    }
                    Text("Your photo stays on this phone.")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(.bottom, 28)
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let image { store.addPersonPhoto(image) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let ui = UIImage(data: data) {
                    store.addPersonPhoto(ui)
                }
                pickerItem = nil
            }
        }
    }
}

/// System camera, one shot back as a UIImage.
struct CameraPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onImage: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.onImage(info[.originalImage] as? UIImage)
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onImage(nil)
            parent.dismiss()
        }
    }
}
