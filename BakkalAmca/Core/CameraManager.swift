import Foundation
import AVFoundation
import UIKit

/// Canlı kamera önizlemesi + anlık fotoğraf çekme.
final class CameraManager: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    @Published var isRunning = false
    @Published private(set) var position: AVCaptureDevice.Position = .back

    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "amca.camera")
    private var configuredPosition: AVCaptureDevice.Position?
    private var continuation: CheckedContinuation<UIImage?, Never>?

    @discardableResult
    func start(position wanted: AVCaptureDevice.Position? = nil) async -> Bool {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        let pos = wanted ?? position
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            queue.async {
                if self.configuredPosition != pos { self.configure(pos) }
                if !self.session.isRunning { self.session.startRunning() }
                c.resume()
            }
        }
        await MainActor.run {
            self.position = pos
            self.isRunning = true
        }
        return true
    }

    func stop() {
        queue.async { self.session.stopRunning() }
        DispatchQueue.main.async { self.isRunning = false }
    }

    func flip() {
        let next: AVCaptureDevice.Position = position == .back ? .front : .back
        position = next
        queue.async { self.configure(next) }
    }

    private func configure(_ pos: AVCaptureDevice.Position) {
        session.beginConfiguration()
        session.sessionPreset = .photo
        for input in session.inputs { session.removeInput(input) }
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
        }
        if !session.outputs.contains(output), session.canAddOutput(output) {
            session.addOutput(output)
        }
        session.commitConfiguration()
        configuredPosition = pos
    }

    /// Kamerayı (gerekirse açıp) bir kare çeker.
    func capture(front: Bool? = nil) async -> UIImage? {
        let wanted: AVCaptureDevice.Position? = front.map { $0 ? .front : .back }
        let needsWarmup = !session.isRunning || (wanted != nil && wanted != configuredPosition)
        guard await start(position: wanted) else { return nil }
        if needsWarmup { try? await Task.sleep(nanoseconds: 900_000_000) } // pozlama otursun

        return await withCheckedContinuation { (c: CheckedContinuation<UIImage?, Never>) in
            queue.async {
                guard self.continuation == nil, !self.output.connections.isEmpty else {
                    c.resume(returning: nil)
                    return
                }
                self.continuation = c
                self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        let image = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        queue.async {
            self.continuation?.resume(returning: image)
            self.continuation = nil
        }
    }
}
