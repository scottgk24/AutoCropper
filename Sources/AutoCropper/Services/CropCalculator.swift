import Foundation
import CoreGraphics

enum CropCalculator {
    /// Computes a crop rectangle in image pixel coordinates (origin top-left)
    /// that keeps the subject in frame with the requested aspect and headroom.
    static func cropRect(
        imageSize: CGSize,
        subject: SubjectDetection?,
        settings: CropSettings
    ) -> (rect: CGRect, usedSubject: Bool) {
        let aspect = settings.resolvedAspectRatio
        guard imageSize.width > 1, imageSize.height > 1, aspect > 0 else {
            return (CGRect(origin: .zero, size: imageSize), false)
        }

        if let subject {
            let rect = subjectAwareCrop(
                imageSize: imageSize,
                subjectBox: subject.boundingBox,
                subjectKind: subject.kind,
                aspect: aspect,
                settings: settings
            )
            return (rect.integral.clamped(to: imageSize), true)
        }

        return (centerCrop(imageSize: imageSize, aspect: aspect).integral.clamped(to: imageSize), false)
    }

    private static func subjectAwareCrop(
        imageSize: CGSize,
        subjectBox: CGRect,
        subjectKind: SubjectDetection.Kind,
        aspect: CGFloat,
        settings: CropSettings
    ) -> CGRect {
        let pad = CGFloat(settings.padding)
        let headroom = CGFloat(settings.headroom)
        let bias = CGFloat(settings.verticalBias).clamped(to: 0.15...0.75)

        // Expand subject: more headroom above for faces; even padding for people.
        let padX = subjectBox.width * pad
        let padY = subjectBox.height * pad
        var focus = subjectBox.insetBy(dx: -padX, dy: -padY)

        if subjectKind == .face {
            let extraTop = subjectBox.height * headroom
            focus.origin.y -= extraTop
            focus.size.height += extraTop
            // Slightly include shoulders under a face box.
            let shoulder = subjectBox.height * 0.55
            focus.size.height += shoulder
        }

        focus = focus.intersection(CGRect(origin: .zero, size: imageSize))
        if focus.isNull || focus.isEmpty {
            focus = subjectBox
        }

        // Start from a crop that matches aspect and fully contains the focus region.
        var crop = containingAspectRect(around: focus, aspect: aspect)

        // Reposition so the subject sits at the requested vertical bias inside the crop.
        let subjectCenter = CGPoint(x: subjectBox.midX, y: subjectBox.midY)
        let desiredSubjectY = crop.minY + crop.height * bias
        let deltaY = subjectCenter.y - desiredSubjectY
        crop.origin.y += deltaY

        // Horizontal: keep subject centered.
        crop.origin.x = subjectCenter.x - crop.width / 2

        // If the crop falls outside the image, shift it back in.
        crop = shiftIntoBounds(crop, imageSize: imageSize)

        // If still too large for the image (subject near edge + tall portrait), shrink to fit
        // while preserving aspect and keeping as much of the subject as possible.
        if crop.width > imageSize.width + 0.5 || crop.height > imageSize.height + 0.5 {
            crop = maxFitAspect(imageSize: imageSize, aspect: aspect, preferCenter: subjectCenter)
        }

        // Final safety: ensure subject center remains inside crop; if not, fall back to center crop.
        if !crop.insetBy(dx: crop.width * 0.05, dy: crop.height * 0.05).contains(subjectCenter) {
            crop = centerCrop(imageSize: imageSize, aspect: aspect)
            // Nudge toward subject if possible.
            crop.origin.x = subjectCenter.x - crop.width / 2
            crop.origin.y = subjectCenter.y - crop.height * bias
            crop = shiftIntoBounds(crop, imageSize: imageSize)
        }

        return crop
    }

    private static func containingAspectRect(around focus: CGRect, aspect: CGFloat) -> CGRect {
        let focusAspect = focus.width / max(focus.height, 1)
        var width = focus.width
        var height = focus.height

        if focusAspect > aspect {
            // Focus is wider than target — grow height.
            height = width / aspect
        } else {
            // Focus is taller — grow width.
            width = height * aspect
        }

        return CGRect(
            x: focus.midX - width / 2,
            y: focus.midY - height / 2,
            width: width,
            height: height
        )
    }

    private static func centerCrop(imageSize: CGSize, aspect: CGFloat) -> CGRect {
        maxFitAspect(imageSize: imageSize, aspect: aspect, preferCenter: CGPoint(x: imageSize.width / 2, y: imageSize.height / 2))
    }

    private static func maxFitAspect(imageSize: CGSize, aspect: CGFloat, preferCenter: CGPoint) -> CGRect {
        let imageAspect = imageSize.width / imageSize.height
        let width: CGFloat
        let height: CGFloat
        if imageAspect > aspect {
            height = imageSize.height
            width = height * aspect
        } else {
            width = imageSize.width
            height = width / aspect
        }
        let rect = CGRect(
            x: preferCenter.x - width / 2,
            y: preferCenter.y - height / 2,
            width: width,
            height: height
        )
        return shiftIntoBounds(rect, imageSize: imageSize)
    }

    private static func shiftIntoBounds(_ rect: CGRect, imageSize: CGSize) -> CGRect {
        var r = rect
        if r.width > imageSize.width {
            r.size.width = imageSize.width
            r.size.height = r.width / (rect.width / max(rect.height, 1))
        }
        if r.height > imageSize.height {
            r.size.height = imageSize.height
            r.size.width = r.height * (rect.width / max(rect.height, 1))
        }
        if r.minX < 0 { r.origin.x = 0 }
        if r.minY < 0 { r.origin.y = 0 }
        if r.maxX > imageSize.width { r.origin.x = imageSize.width - r.width }
        if r.maxY > imageSize.height { r.origin.y = imageSize.height - r.height }
        return r
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

private extension CGRect {
    func clamped(to imageSize: CGSize) -> CGRect {
        var r = self
        r.origin.x = max(0, r.origin.x)
        r.origin.y = max(0, r.origin.y)
        r.size.width = min(r.width, imageSize.width - r.origin.x)
        r.size.height = min(r.height, imageSize.height - r.origin.y)
        return r
    }
}
