# Nexus

Nexus is a SwiftUI app for managing conversations, projects, attachments, local runtime workflows, and device-to-device continuity features across Apple platforms — including iOS, macOS, and watchOS.

## Overview

The app combines:

- SwiftUI for the UI layer
- SwiftData for local persistence
- CloudKit and iCloud Drive integration for sync and mirrored storage
- Handoff and nearby discovery for continuity workflows
- Attachment import flows for files, photos, camera capture, and document scan
- Local runtime and background task support for on-device workflows
- Apple Watch companion app with on-wrist conversation, tool calling, and LLM-based chat naming

The main app entry point is `Nexus/App/NexusApp.swift`.

## Repository Layout

- `Nexus`: iOS and macOS application source
- `NexusAgentCore`: shared agent engine, tool configuration, and prompt support
- `NexusWatch Watch App`: watchOS companion app
- `NexusTests`: unit and integration tests
- `NexusUITests`: UI tests
- `NexusWatch Watch AppTests`: Watch app tests
- `NexusWatch Watch AppUITests`: Watch app UI tests
- `Nexus.xcodeproj`: Xcode project
- `Design.md`: design notes
- `scripts`: utility scripts

## Core Areas

- Conversations: transcript, branching, summaries, import/export, attachments
- Projects: managed workspaces for project-backed conversations and imported files
- Continuity: Handoff, nearby live state, and mirrored conversation import
- Sync: CloudKit-backed persistence and iCloud Drive sync services
- Settings: provider, runtime, storage, debugging, prompt, and skill configuration
- Watch: on-wrist chat with Foundation Models and OpenAI-compatible HTTP providers, tool execution, and automatic chat title generation

## Requirements

- Xcode with current Apple SDKs
- Apple platform targets supported by the project configuration (iOS 26+, macOS 26+, watchOS 26+)
- iCloud / CloudKit entitlements enabled for sync-related features

## Build

Open the project in Xcode:

```bash
open Nexus.xcodeproj
```

Build from the command line:

```bash
xcodebuild -project Nexus.xcodeproj -scheme Nexus -destination 'generic/platform=iOS' build
```

For macOS builds:

```bash
xcodebuild -project Nexus.xcodeproj -scheme Nexus -destination 'generic/platform=macOS' build
```

For watchOS builds:

```bash
xcodebuild -project Nexus.xcodeproj -scheme 'NexusWatch Watch App' -destination 'generic/platform=watchOS' build
```

## Test

Run tests from Xcode, or use:

```bash
xcodebuild test -project Nexus.xcodeproj -scheme Nexus -destination 'platform=macOS'
```

## Notes

- Some functionality depends on Apple services and entitlements, especially CloudKit, iCloud Drive, camera, photo library, and nearby continuity features.
- The app contains platform-specific code paths for macOS, iOS, and watchOS.
- The watchOS companion app supports Foundation Models (on-device) and OpenAI-compatible HTTP providers for chat, with a subset of the tool calling capabilities available on iOS/macOS.
