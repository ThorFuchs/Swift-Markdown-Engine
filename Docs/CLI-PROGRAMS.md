# Finished programs

`Scripts/package_cli.py` builds `mdc` for people without Swift. Each archive holds the program, the resource bundles
it reads beside itself, and the licenses of what it is built from. The workflow `CLI programs` builds the three archives,
installs them on fresh systems and keeps them for 30 days. It publishes nothing.

| Archive | Runs on | Diagrams |
|---|---|---|
| `macos-arm64` | macOS 15 and newer, Apple silicon | all engines |
| `linux-x86_64`, `linux-arm64` | any distribution: linked statically, no system libraries | none; the source stays, `--strict` refuses |

No diagram engine runs on Linux today, also not in a build from source. The Linux programs are therefore built without
the trait `Diagrams`, which would only add HarfBuzz and FreeType as requirements. They need the static Linux SDK of the
Swift release that builds them.

## With a release

Optional, and no release gate.

1. Dispatch `CLI programs` on the release tag and download the archives with
   `gh run download RUN --pattern 'mdc-program-*'`.
2. On a Mac with a "Developer ID Application" certificate and a stored notary login, sign and notarize the macOS archive:

   ```sh
   python3 Scripts/notarize_cli.py swift-markdown-VERSION-macos-arm64.tar.gz --output DIRECTORY
   ```

3. Attach the archive it writes, not the one from the workflow, together with the two Linux archives and the `.sha256`
   files.
4. Update the formula in [homebrew-tap](https://github.com/ThorFuchs/homebrew-tap). The program and its bundles must stay in
   one directory.

Certificate and login stay in the Mac's keychain.
