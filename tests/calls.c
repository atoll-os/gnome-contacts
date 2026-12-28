/*
 * SPDX-FileCopyrightText: 2026 The Atoll authors
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/* Counts the calls that are too expensive for a row that scrolls by. These functions of the program come
 * before the ones of the libraries, also for the libraries themselves. */

#define _GNU_SOURCE
#include <adwaita.h>
#include <dlfcn.h>
#include <glycin.h>

#include "calls.h"

unsigned int calls_find_app = 0;
unsigned int calls_popover = 0;
unsigned int calls_name = 0;
unsigned int calls_decode = 0;

GAppInfo *
g_app_info_get_default_for_uri_scheme (const char *scheme)
{
  GAppInfo *(*real) (const char *) = dlsym (RTLD_NEXT, "g_app_info_get_default_for_uri_scheme");

  calls_find_app++;
  return real (scheme);
}

/* What Priel does for a menu: it makes the widgets for all its items */
GtkWidget *
gtk_popover_menu_new_from_model_full (GMenuModel *model, GtkPopoverMenuFlags flags)
{
  GtkWidget *(*real) (GMenuModel *, GtkPopoverMenuFlags) = dlsym (RTLD_NEXT, "gtk_popover_menu_new_from_model_full");

  calls_popover++;
  return real (model, flags);
}

GtkWidget *
gtk_popover_menu_new_from_model (GMenuModel *model)
{
  GtkWidget *(*real) (GMenuModel *) = dlsym (RTLD_NEXT, "gtk_popover_menu_new_from_model");

  calls_popover++;
  return real (model);
}

void
gtk_popover_menu_set_menu_model (GtkPopoverMenu *popover, GMenuModel *model)
{
  void (*real) (GtkPopoverMenu *, GMenuModel *) = dlsym (RTLD_NEXT, "gtk_popover_menu_set_menu_model");

  calls_popover++;
  real (popover, model);
}

/* Not expensive, but once for each contact that a row gets */
void
adw_avatar_set_text (AdwAvatar *avatar, const char *text)
{
  void (*real) (AdwAvatar *, const char *) = dlsym (RTLD_NEXT, "adw_avatar_set_text");

  calls_name++;
  real (avatar, text);
}

/* The pictures are the ones of the test, and where a package is built there is no sandbox to be had */
GlyLoader *
gly_loader_new_for_stream (GInputStream *stream)
{
  GlyLoader *(*real) (GInputStream *) = dlsym (RTLD_NEXT, "gly_loader_new_for_stream");
  GlyLoader *loader = real (stream);

  calls_decode++;
  gly_loader_set_sandbox_selector (loader, GLY_SANDBOX_SELECTOR_NOT_SANDBOXED);
  return loader;
}
