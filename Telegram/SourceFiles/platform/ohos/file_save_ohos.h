/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#pragma once

#include <QtCore/QString>

namespace Platform::File {

void Initialize();

[[nodiscard]] QString StagingDirectory();
[[nodiscard]] QString StagedPathForSave(const QString &suggestedName);
void StartStagingWatch();

[[nodiscard]] QString DownloadDirectory();
void RequestDownloadDirectory();
void RefreshDownloadDirectory();

void HandleDownloadedFile(const QString &path);

bool OpenWithChooser(const QString &path);

} // namespace Platform::File
