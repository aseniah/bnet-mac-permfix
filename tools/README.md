# Publishing a version

Commit everything on main, then run this with the version and its release notes. It needs
[gh](https://cli.github.com), signed in:

    tools/release.sh 1.2.1 "The app now opens faster."

It commits the notes as `release-notes.md` and pushes main and a tag. GitHub then builds and publishes the app.
Don't push a tag by hand, or the release gets the previous version's notes.

The script follows the build and restarts it if GitHub has no free Mac for it. Control-C stops only the
following. To go on later:

    tools/watch-release.sh
