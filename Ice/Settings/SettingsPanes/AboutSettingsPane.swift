//
//  AboutSettingsPane.swift
//  藏栏
//
//  本文件由 Ice（© Jordan Baird，GPL-3.0）修改而来。
//

import SwiftUI

struct AboutSettingsPane: View {
    @Environment(\.openURL) private var openURL

    private var upstreamURL: URL {
        // swiftlint:disable:next force_unwrapping
        URL(string: "https://github.com/jordanbaird/Ice")!
    }

    private var sourceURL: URL {
        // swiftlint:disable:next force_unwrapping
        URL(string: "https://github.com/MufuDe/canglan")!
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                Divider()
                credits
                HStack(spacing: 8) {
                    Button("原项目主页") {
                        openURL(upstreamURL)
                    }
                    Button("本程序源码") {
                        openURL(sourceURL)
                    }
                    Spacer(minLength: 0)
                    Button("退出藏栏") {
                        NSApp.terminate(nil)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(24)
            .frame(maxWidth: 620, alignment: .leading)
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 14) {
            if let nsImage = NSImage(named: NSImage.applicationIconName) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 72, height: 72)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("藏栏")
                    .font(.system(size: 30, weight: .semibold))

                Text("版本 \(Constants.versionString)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)

                Text("只做一件事：把菜单栏图标藏起来")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var credits: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("致敬")
                .font(.system(size: 13, weight: .semibold))

            Text("本程序在 Ice 0.11.12（作者 Jordan Baird，GPL-3.0）的基础上裁剪重写而成。菜单栏图标搬运的核心逻辑来自 Ice，这份功劳属于原作者。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("按 GPL-3.0 要求，本程序同样以 GPL-3.0 发布，源码可自由获取与修改。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
