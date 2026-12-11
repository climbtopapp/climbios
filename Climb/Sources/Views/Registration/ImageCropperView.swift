import PhotosUI
import SwiftUI
import UIKit

/// Identifiable wrapper for presenting ImageCropperView reliably via `.sheet(item:)`
struct CropImageItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

extension UIImage {
    /// Normalizes EXIF imageOrientation to `.up` and downscales oversized photos so cropping and uploading are fast and properly oriented.
    func normalizedUpImage(maxDimension: CGFloat = 1600) -> UIImage {
        guard size.width > 0, size.height > 0 else { return self }

        let maxEdge = max(size.width, size.height)
        if imageOrientation == .up && scale == 1.0 && maxEdge <= maxDimension {
            return self
        }
        let scaleFactor = maxEdge > maxDimension ? (maxDimension / maxEdge) : 1.0
        let targetSize = CGSize(
            width: max(1, (size.width * scaleFactor).rounded()),
            height: max(1, (size.height * scaleFactor).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            self.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    /// Safely decodes image Data and normalizes orientation to `.up`.
    static func loadNormalized(from data: Data, maxDimension: CGFloat = 1600) -> UIImage? {
        guard let decoded = UIImage(data: data) else { return nil }
        return decoded.normalizedUpImage(maxDimension: maxDimension)
    }
}

/// Native iOS camera capture sheet wrapping UIImagePickerController
struct CameraImagePicker: UIViewControllerRepresentable {
    let onImagePicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let parent: CameraImagePicker

        init(_ parent: CameraImagePicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let captured = info[.originalImage] as? UIImage
            parent.dismiss()
            guard let captured else { return }
            Task {
                async let normalizedTask = Task.detached(priority: .userInitiated) {
                    captured.normalizedUpImage()
                }.value
                try? await Task.sleep(for: .milliseconds(350))
                let normalized = await normalizedTask
                await MainActor.run {
                    self.parent.onImagePicked(normalized)
                }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Shared source-chooser (Camera / Photo Library), background orientation normalization, and cropper flow
struct PhotoSelectionFlowModifier: ViewModifier {
    @Binding var showSourceDialog: Bool
    @Binding var isPreparingPhoto: Bool
    let onError: (String) -> Void
    let onCropped: (UIImage) -> Void

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showLibraryPicker = false
    @State private var showCameraPicker = false
    @State private var cropItem: CropImageItem?

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Select Photo", isPresented: $showSourceDialog, titleVisibility: .visible) {
                Button("Take Photo") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            showCameraPicker = true
                        } else {
                            onError("Camera is not available on this device.")
                        }
                    }
                }
                Button("Choose from Library") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        showLibraryPicker = true
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .photosPicker(isPresented: $showLibraryPicker, selection: $selectedPhotoItem, matching: .images)
            .fullScreenCover(isPresented: $showCameraPicker) {
                CameraImagePicker { captured in
                    cropItem = CropImageItem(image: captured)
                }
                .ignoresSafeArea()
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                selectedPhotoItem = nil
                isPreparingPhoto = true
                Task {
                    do {
                        if let data = try await newItem.loadTransferable(type: Data.self) {
                            let normalized = await Task.detached(priority: .userInitiated) {
                                UIImage.loadNormalized(from: data)
                            }.value
                            if let normalized {
                                cropItem = CropImageItem(image: normalized)
                            } else {
                                onError("Could not load selected photo. Please try another.")
                            }
                        } else {
                            onError("Could not read selected photo.")
                        }
                    } catch {
                        onError("Failed to load photo. Please try again.")
                    }
                    isPreparingPhoto = false
                }
            }
            .sheet(item: $cropItem) { item in
                ImageCropperView(image: item.image) { cropped in
                    cropItem = nil
                    onCropped(cropped)
                }
            }
    }
}

extension View {
    func photoSelectionFlow(
        showSourceDialog: Binding<Bool>,
        isPreparingPhoto: Binding<Bool>,
        onError: @escaping (String) -> Void,
        onCropped: @escaping (UIImage) -> Void
    ) -> some View {
        modifier(PhotoSelectionFlowModifier(
            showSourceDialog: showSourceDialog,
            isPreparingPhoto: isPreparingPhoto,
            onError: onError,
            onCropped: onCropped
        ))
    }
}

/// Image cropper view with pan and zoom, outputting an upright 600x600 square crop
struct ImageCropperView: View {
    let image: UIImage
    let onCropped: (UIImage) -> Void

    @Environment(\.dismiss) var dismiss

    @State private var scale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var lastScale: CGFloat = 1.0
    @State private var isPinching = false

    private let viewportSize: CGFloat = 250
    private let outputSize: CGFloat = 600
    private let normalizedImage: UIImage

    init(image: UIImage, onCropped: @escaping (UIImage) -> Void) {
        self.image = image
        self.normalizedImage = image.normalizedUpImage()
        self.onCropped = onCropped
    }

    private var baseImageSize: CGSize {
        guard normalizedImage.size.width > 0, normalizedImage.size.height > 0 else {
            return CGSize(width: viewportSize, height: viewportSize)
        }
        let aspect = normalizedImage.size.width / normalizedImage.size.height
        if aspect > 1 {
            return CGSize(width: viewportSize * aspect, height: viewportSize)
        } else {
            return CGSize(width: viewportSize, height: viewportSize / aspect)
        }
    }

    private func clampedOffset(_ proposed: CGSize, forScale targetScale: CGFloat) -> CGSize {
        let drawWidth = baseImageSize.width * targetScale
        let drawHeight = baseImageSize.height * targetScale
        let maxOffsetX = max(0, (drawWidth - viewportSize) / 2.0)
        let maxOffsetY = max(0, (drawHeight - viewportSize) / 2.0)
        return CGSize(
            width: min(maxOffsetX, max(-maxOffsetX, proposed.width)),
            height: min(maxOffsetY, max(-maxOffsetY, proposed.height))
        )
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 15) {
                Text("Crop Photo")
                    .font(ClimbTheme.displayFont(size: 28))
                    .fontWeight(.bold)

                Text("Drag and zoom to focus on your face.")
                    .font(ClimbTheme.bodyFont(size: 13))
                    .foregroundColor(ClimbTheme.textMuted)

                // Crop viewport
                ZStack {
                    Image(uiImage: normalizedImage)
                        .resizable()
                        .frame(
                            width: baseImageSize.width * scale,
                            height: baseImageSize.height * scale
                        )
                        .offset(offset)
                }
                .frame(width: viewportSize, height: viewportSize)
                .background(ClimbTheme.bgPrimary)
                .contentShape(Rectangle())
                .clipped()
                .overlay(
                    Rectangle()
                        .stroke(ClimbTheme.borderColor, lineWidth: 2)
                )
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            let proposed = CGSize(
                                width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height
                            )
                            offset = clampedOffset(proposed, forScale: scale)
                        }
                        .onEnded { _ in
                            lastOffset = offset
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            isPinching = true
                            let newScale = min(max(lastScale * value, 1.0), 3.0)
                            scale = newScale
                            offset = clampedOffset(offset, forScale: newScale)
                        }
                        .onEnded { _ in
                            isPinching = false
                            lastScale = scale
                            lastOffset = offset
                        }
                )

                // Zoom slider
                HStack(spacing: 10) {
                    Image(systemName: "minus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(ClimbTheme.textMuted)

                    Slider(value: $scale, in: 1...3, step: 0.01)
                        .tint(ClimbTheme.primaryColor)
                        .onChange(of: scale) { _, newVal in
                            if !isPinching {
                                lastScale = newVal
                                offset = clampedOffset(offset, forScale: newVal)
                                lastOffset = offset
                            }
                        }

                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(ClimbTheme.textMuted)
                }
                .padding(.horizontal)

                // Buttons
                HStack(spacing: 10) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .buttonStyle(BrutalistSecondaryButtonStyle())
                    .frame(maxWidth: .infinity)

                    Button("Apply") {
                        let cropped = cropImage()
                        onCropped(cropped)
                    }
                    .buttonStyle(BrutalistPrimaryButtonStyle())
                    .frame(maxWidth: .infinity)
                }
                .padding(.top, 10)

                Spacer()
            }
            .padding(20)
            .background(ClimbTheme.bgSecondary)
            .navigationBarHidden(true)
        }
    }

    private func cropImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: outputSize, height: outputSize), format: format)

        let finalOffset = clampedOffset(offset, forScale: scale)
        let drawWidth = baseImageSize.width * scale
        let drawHeight = baseImageSize.height * scale
        let imgX = (viewportSize - drawWidth) / 2.0 + finalOffset.width
        let imgY = (viewportSize - drawHeight) / 2.0 + finalOffset.height
        let scaleRatio = outputSize / viewportSize

        let drawRect = CGRect(
            x: imgX * scaleRatio,
            y: imgY * scaleRatio,
            width: drawWidth * scaleRatio,
            height: drawHeight * scaleRatio
        )

        return renderer.image { _ in
            normalizedImage.draw(in: drawRect)
        }
    }
}
