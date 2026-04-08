//
//  SecretShareUIPrimitives.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct SecretShareQRCodeView: View {
    let payload: String

    private let context = CIContext()
    private let filter = CIFilter.qrCodeGenerator()

    var body: some View {
        if let qrImage {
            Image(uiImage: qrImage)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 240, maxHeight: 240)
                .padding(16)
                .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .frame(maxWidth: .infinity)
        }
    }

    private var qrImage: UIImage? {
        filter.message = Data(payload.utf8)
        guard let outputImage = filter.outputImage else { return nil }
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

struct SecretShareCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WalletTheme.cardFill, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct SecretShareStatusPill: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(WalletTheme.primaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(WalletTheme.glassFill, in: Capsule())
    }
}
