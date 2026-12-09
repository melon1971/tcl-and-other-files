Format: 3.0 (quilt)
Source: kvirc
Binary: kvirc, libkvilib5, kvirc-modules, kvirc-data
Architecture: any all
Version: 4:5.2.6-2+hardened4
Maintainer: Local Packager <root@localhost>
Homepage: https://www.kvirc.net/
Standards-Version: 4.7.0
Vcs-Browser: https://salsa.debian.org/qt-kde-team/extras/kvirc
Vcs-Git: https://salsa.debian.org/qt-kde-team/extras/kvirc.git
Build-Depends: cmake (>= 3.16.0), debhelper-compat (= 13), dh-sequence-kf6, extra-cmake-modules, libenchant-2-dev, libkf6coreaddons-dev, libkf6i18n-dev, libkf6kio-dev, libkf6notifications-dev, libkf6parts-dev, libkf6service-dev, libkf6statusnotifieritem-dev, libkf6windowsystem-dev, libkf6xmlgui-dev, libperl-dev, libphonon4qt6-dev, libssl-dev, libx11-dev, libxrender-dev, pkgconf, python3-dev, qt6-5compat-dev, qt6-base-dev, qt6-multimedia-dev, qt6-svg-dev, zlib1g-dev
Build-Depends-Indep: doxygen <!nodoc>, graphviz <!nodoc>
Package-List:
 kvirc deb net optional arch=any
 kvirc-data deb net optional arch=all
 kvirc-modules deb oldlibs optional arch=any
 libkvilib5 deb oldlibs optional arch=any
Checksums-Sha1:
 92b9ec30f7ce84c08904a68656be9c3f5164ee71 6336310 kvirc_5.2.6.orig.tar.gz
 3853a8215315f86742e279ca80db96fd49601ffb 38172 kvirc_5.2.6-2+hardened4.debian.tar.xz
Checksums-Sha256:
 e8de989b5df8d9286da3e26146682a349fe496864dc2e7d7eae8dc27167fdd25 6336310 kvirc_5.2.6.orig.tar.gz
 b4a3dd47db27556a1d02831a96b5359e524eea09cd4709aaa28531f2b217a134 38172 kvirc_5.2.6-2+hardened4.debian.tar.xz
Files:
 9535b5704b14987bf0a90a1c25fb4456 6336310 kvirc_5.2.6.orig.tar.gz
 acb598a6085799ce5f35319f307436c6 38172 kvirc_5.2.6-2+hardened4.debian.tar.xz
Original-Maintainer: Debian KDE Extras Team <pkg-kde-extras@lists.alioth.debian.org>
