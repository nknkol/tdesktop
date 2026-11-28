/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "core/sharing_restrictions.h"

#include "core/application.h"
#include "core/core_settings.h"

#include <atomic>

namespace Core {
namespace {

std::atomic<bool> Value = false;
std::atomic<bool> Loaded = false;

void Load() {
	Value.store(
		App().settings().readPref<bool>(kSharingRestrictionsDisabledKey, false),
		std::memory_order_relaxed);
	Loaded.store(true, std::memory_order_relaxed);
}

} // namespace

bool SharingRestrictionsDisabled() {
	if (!Loaded.load(std::memory_order_relaxed)) {
		Load();
	}
	return Value.load(std::memory_order_relaxed);
}

void SetSharingRestrictionsDisabled(bool value) {
	Value.store(value, std::memory_order_relaxed);
	Loaded.store(true, std::memory_order_relaxed);
}

} // namespace Core
