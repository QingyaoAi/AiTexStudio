#!/usr/bin/env sh

# Exit on errors
#set -e

echo "package build into zip for win"
# workaround for botched qt6 installation
if [ -f /mingw64/bin/qmake-qt6.exe ]; then 
cp /mingw64/bin/qmake-qt6.exe /mingw64/bin/qmake.exe
fi
if [ -f /ucrt64/bin/qmake-qt6.exe ]; then 
cp /ucrt64/bin/qmake-qt6.exe /ucrt64/bin/qmake.exe 
fi
echo "copy qt dlls and plugins"
mkdir -p package-zip
cp AiTexStudio.exe package-zip/
cd package-zip
#cp /mingw64/bin/libicudt68.dll /mingw64/bin/icudt68.dll
# copy of translations apparently broken currently
windeployqt6  --no-qml --qmlcore --no-translations AiTexStudio.exe
echo "copy dlls"
#ldd AiTexStudio.exe | awk '{print $3}'| grep ming | xargs -I{} cp -u {} .
ldd AiTexStudio.exe | awk '{print $3}'| grep clang | xargs -I{} cp -u {} .
# force ssl/crypto copy
#ldd AiTexStudio.exe | awk '{print $3}'| grep libcrypto | xargs -I{} cp -u {} .
#ldd AiTexStudio.exe | awk '{print $3}'| grep libssl | xargs -I{} cp -u {} .
# check copied dlls
echo "check dlls"
ldd AiTexStudio.exe
cd ..
echo "copy directories"
mkdir -p ./package-zip/translations
cp -r ../translation/texstudio*.qm ./package-zip/translations
cp -r $MSYSTEM_PREFIX/share/qt6/translations/qt_*.qm ./package-zip/translations
cp -r $MSYSTEM_PREFIX/share/qt6/translations/qtbase_*.qm ./package-zip/translations
cp -r $MSYSTEM_PREFIX/share/qt6/translations/qtmultimedia_*.qm ./package-zip/translations
cp -r ../templates package-zip
mkdir -p ./package-zip/help
cp -r ../utilities/manual/build package-zip/help
cp ../utilities/manual/source/CHANGELOG.md package-zip/help
cp ../utilities/latex2e.css package-zip/help
cp ../utilities/list.png package-zip/help
cp ../utilities/latex2e.html package-zip/help
cp -r ../utilities/dictionaries package-zip/dictionaries
cp -r ../utilities/TexTablet package-zip/TexTablet
mkdir -p package-zip/share
cp -r package-zip/tls .
cp -r ../utilities/fonts package-zip/share/fonts
# poppler data
cd package-zip
cp -r $MSYSTEM_PREFIX/share/poppler share
cd ..
echo "make installer"
cp ../utilities/AiTexStudio-msys.nsi .
cp ../utilities/FileAssociation.nsh .
/clang64/bin/makensis AiTexStudio-msys.nsi # skip for now
# zip package
cd package-zip
mkdir config
zip -r ./AiTexStudio-win-qt6-${VERSION_NAME}.zip *

cd ..
sha256sum ./AiTexStudio_installer.exe
sha256sum ./AiTexStudio.exe
sha256sum ./package-zip/AiTexStudio-win-qt6-${VERSION_NAME}.zip
cp ./package-zip/AiTexStudio-win-qt6-${VERSION_NAME}.zip ../AiTexStudio-${GIT_VERSION}-win-arm-portable-qt6.zip
cp ./AiTexStudio_installer.exe ../AiTexStudio-${GIT_VERSION}-win-qt6.exe
cp ./AiTexStudio_installer.exe ../AiTexStudio-${GIT_VERSION}-win-arm-qt6.exe
cp ./AiTexStudio_installer.exe ../AiTexStudio-win-qt6-${VERSION_NAME}.exe
cp ./AiTexStudio_installer.exe ../AiTexStudio-win-arm-qt6-${VERSION_NAME}.exe
