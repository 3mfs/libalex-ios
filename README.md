# libalex

![Xcode](https://img.shields.io/badge/Xcode-26.0-blue?logo=Xcode&logoColor=white)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-red?logo=Swift&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-17.0+-green?logo=apple&logoColor=white)
![watchOS](https://img.shields.io/badge/watchOS-10+-green?style=flat&logo=apple&logoColor=white)

![libalex](images/AudioBooth.png)

Your personal audiobook companion for Audiobookshelf.

libalex is a streamlined iOS client designed exclusively for Audiobookshelf users who value simplicity and performance. Built with a focus on essential audiobook listening features, libalex delivers a clean, distraction-free experience for your self-hosted audiobook library.

## Features

- **Pure Audiobookshelf Integration** - Connect seamlessly to your personal Audiobookshelf server
- **Focused Audiobook Experience** - Purpose-built interface optimized for audiobook listening
- **Essential Playback Controls** - Variable speed, sleep timer, and chapter navigation
- **Progress Synchronization** - Keep your listening progress in sync across devices
- **Offline Downloads** - Download audiobooks for listening without an internet connection
- **Library Browsing** - Explore your books, authors, series, and collections
- **Background Playback** - Continue listening while using other apps
- **Lock Screen Controls** - Standard media controls on your lock screen
- **Apple Watch Support** - Control playback and browse your library from your wrist
- **Clean, Native Design** - Intuitive interface that feels at home on iOS

libalex focuses on what matters most: enjoying your audiobooks. No unnecessary features, no bloat - just a reliable, efficient way to access your Audiobookshelf library on your iPhone, iPad, and Apple Watch.

## Requirements

- iOS 17.0 or later
- watchOS 10.0 or later
- An existing [Audiobookshelf](https://audiobookshelf.org) or AudioSilo server

**Note:** libalex requires an existing Audiobookshelf or AudioSilo server to function. The app does not include any media content.

### AudioSilo Bookmark Sync (Optional)

AudioSilo does not include built-in bookmark endpoints. To enable cross-device bookmark sync on your NAS without modifying the AudioSilo image, see the [AudioSilo Bookmark Sidecar guide](bookmark-sidecar/README.md).

## Installation

### Building from Source

1. Clone the repository:
```
git clone https://github.com/3mfs/libalex-ios.git
cd libalex-ios
```
2. Open the project in Xcode 26
3. Build and run the project on your device or simulator


## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

**Note:** This project is in active early development. The main branch may be rebased and force-pushed to keep the git history clean. Apologies for any inconvenience this may cause!

### Getting Started

1. Fork the repository
2. Clone your fork and install pre-commit hooks:
```
git clone https://github.com/3mfs/libalex-ios.git
cd libalex-ios
pre-commit install
```
3. Create your feature branch (`git checkout -b feature/amazing-feature`)
4. Make your changes following the project guidelines
5. Commit your changes (`git commit -m 'Add some amazing feature'`)
6. Push to the branch (`git push origin feature/amazing-feature`)
7. Open a Pull Request

### Guidelines

- Follow the View/Model/ViewModel architecture pattern
- Use Swift 6.2 with modern concurrency (async/await)
- Keep changes simple and focused
- Test on iPhone, iPad, and Apple Watch when applicable

## Privacy

libalex takes your privacy seriously. See [PRIVACY.md](PRIVACY.md) for details on data handling and privacy practices.

## License

This project is licensed under the Mozilla Public License Version 2.0 - see the [LICENSE](LICENSE) file for details.

## Disclaimer

libalex is an independent client application and is not affiliated with the Audiobookshelf project.

## Support

If you encounter any issues or have questions:

- Open an issue on [GitHub](https://github.com/3mfs/libalex-ios/issues)
- Visit the [Audiobookshelf documentation](https://www.audiobookshelf.org/docs) for server-related questions

## Dependencies

- [SimpleKeychain](https://github.com/auth0/SimpleKeychain) - Secure credential storage
- [KSCrash](https://github.com/kstenerud/KSCrash) - Local crash reporting and diagnostics
- [Nuke](https://github.com/kean/Nuke) - Efficient image loading and caching
- [Pulse](https://github.com/kean/Pulse) - Network logger and debugging tool
- [Readium Swift Toolkit](https://github.com/readium/swift-toolkit) - EPUB and PDF ebook reader
- [RevenueCat](https://www.revenuecat.com) - In-app purchase support
- [RichText](https://github.com/NuPlay/RichText) - RichText HTML rendering

## Acknowledgments

- [Audiobookshelf](https://github.com/advplyr/audiobookshelf) - For creating an amazing self-hosted audiobook server
