;;; go-mod-ts-extras-mode.el --- Pkg.go.dev extras  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Daniel Nagy

;; SPDX-License-Identifier: AGPL-3.0-or-later

;; This file is free software: you can redistribute it and/or modify
;; it under the terms of the GNU Affero General Public License as
;; published by the Free Software Foundation, either version 3 of the
;; License, or (at your option) any later version.

;; This file is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU Affero General Public License for more details.

;; You should have received a copy of the GNU Affero General Public
;; License along with this file.  If not, see
;; <https://www.gnu.org/licenses/>.

;; Author: Daniel Nagy <danielnagy@posteo.de>
;; Version: 0.1.0
;; Keywords: languages, tools
;; Package-Requires: ((emacs "31.1"))
;; URL: https://github.com/nagy/go-mod-ts-extras-mode

;;; Commentary:

;; This package provides `go-mod-ts-extras-mode', a minor mode that adds
;; go.mod-specific enhancements to `go-mod-ts-mode' buffers:
;;
;;   - URL detection: `thing-at-point' for 'url returns the pkg.go.dev
;;     page for the Go module path under point.
;;
;;   - Filename detection: `thing-at-point' for 'filename returns the
;;     local module cache directory for the module under point.
;;
;;   - Underline highlighting: module_path nodes inside require and
;;     replace specs are underlined via treesit font-lock rules.
;;
;; Usage:
;;     (add-hook 'go-mod-ts-mode-hook #'go-mod-ts-extras-mode)
;;
;; Or manually:  M-x go-mod-ts-extras-mode RET

;;; Code:

(require 'go-ts-mode)
(require 'thingatpt)
(require 'cl-lib)
(require 'treesit)

(defgroup go-mod-ts-extras nil
  "Customization group for go.mod extras in `go-mod-ts-mode'."
  :group 'go
  :prefix "go-mod-ts-extras-")

(defvar go-mod-ts-extras-mode)

(defcustom go-mod-ts-extras-pkg-url-template
  "https://pkg.go.dev/%s@%s"
  "Template for the pkg.go.dev URL of a Go module.
`%s' placeholders receive the module path and version, respectively."
  :type 'string
  :group 'go-mod-ts-extras)

(defcustom go-mod-ts-extras-pkg-file-prefix nil
  "Directory prefix for Go module file paths.
If nil, the value of the GOMODCACHE environment variable is used,
falling back to $GOPATH/pkg/mod and then ~/go/pkg/mod/."
  :type '(choice (const :tag "GOMODCACHE or ~/go/pkg/mod" nil)
                 (directory :tag "Custom prefix"))
  :group 'go-mod-ts-extras)

(defun go-mod-ts-extras--pkg-file-prefix ()
  "Return the configured Go module cache directory prefix."
  (or go-mod-ts-extras-pkg-file-prefix
      (getenv "GOMODCACHE")
      (let ((gopath (or (getenv "GOPATH")
                        (expand-file-name "~/go"))))
        (expand-file-name "pkg/mod/" gopath))))

(defun go-mod-ts-extras--policy ()
  "Return current policy values from user options and environment.
The plist has :url-template, :pkg-file-prefix, and :goprivate."
  (list :url-template go-mod-ts-extras-pkg-url-template
        :pkg-file-prefix (go-mod-ts-extras--pkg-file-prefix)
        :goprivate (getenv "GOPRIVATE")))

(defcustom go-mod-ts-extras-highlight-modules t
  "When non-nil, underline module paths in require/replace specs."
  :type 'boolean
  :set (lambda (symbol value &optional buffer-local)
         (if buffer-local
             (progn
               (set-local symbol value)
               (when (and (bound-and-true-p go-mod-ts-extras-mode)
                          (derived-mode-p 'go-mod-ts-mode))
                 (go-mod-ts-extras--sync-font-lock)))
           (set-default symbol value)
           (dolist (buffer (buffer-list))
             (with-current-buffer buffer
               (when (and (bound-and-true-p go-mod-ts-extras-mode)
                          (derived-mode-p 'go-mod-ts-mode))
                 (go-mod-ts-extras--sync-font-lock))))))
  :group 'go-mod-ts-extras)

(defface go-mod-ts-extras-module-path-face
  '((t :underline t))
  "Face for module paths inside require/replace specs."
  :group 'go-mod-ts-extras)

(defvar go-mod-ts-extras--font-lock-rules
  (treesit-font-lock-rules
   :language 'gomod
   :override t
   :feature 'go-mod-extras
   '((require_spec (module_path) @go-mod-ts-extras-module-path-face)
     (replace_spec (module_path) @go-mod-ts-extras-module-path-face)))
  "Treesit font-lock rules for go.mod module-path highlighting.")

(defun go-mod-ts-extras--font-lock-feature-present-p ()
  "Return non-nil when the go-mod-extras font-lock feature is installed."
  (cl-some (lambda (setting)
             (eq (treesit-font-lock-setting-feature setting)
                 'go-mod-extras))
           treesit-font-lock-settings))

(defun go-mod-ts-extras--font-lock-feature-enabled-p ()
  "Return non-nil when our font-lock feature is installed and enabled."
  (cl-some (lambda (setting)
             (and (eq (treesit-font-lock-setting-feature setting)
                      'go-mod-extras)
                  (treesit-font-lock-setting-enable setting)))
           treesit-font-lock-settings))

(defun go-mod-ts-extras--sync-font-lock ()
  "Sync the go-mod-extras feature with mode and option state."
  (let ((present (go-mod-ts-extras--font-lock-feature-present-p))
        (enabled (go-mod-ts-extras--font-lock-feature-enabled-p))
        (wanted (and go-mod-ts-extras-mode
                     go-mod-ts-extras-highlight-modules
                     (derived-mode-p 'go-mod-ts-mode)
                     (treesit-ready-p 'gomod))))
    (cond
     ((and wanted (not present))
      (treesit-add-font-lock-rules go-mod-ts-extras--font-lock-rules)
      ;; Enable just our feature.  A bare
      ;; `treesit-font-lock-recompute-features' call would reset enablement
      ;; from `treesit-font-lock-feature-list', which does not contain
      ;; `go-mod-extras', silently disabling our rule.
      (treesit-font-lock-recompute-features '(go-mod-extras))
      (font-lock-flush)
      (font-lock-ensure))
     ((and wanted (not enabled))
      (treesit-font-lock-recompute-features '(go-mod-extras))
      (font-lock-flush)
      (font-lock-ensure))
     ((and (not wanted) present)
      (setq-local treesit-font-lock-settings
                  (cl-remove 'go-mod-extras treesit-font-lock-settings
                             :key #'treesit-font-lock-setting-feature))
      (font-lock-flush)
      (font-lock-ensure)))))

;;; Tree-sitter helpers

(defun go-mod-ts-extras--find-spec-node (node)
  "Walk up from NODE to find a require_spec or replace_spec ancestor.
Returns the spec node, or nil."
  (treesit-parent-until
   node
   (lambda (n)
     (member (treesit-node-type n) '("require_spec" "replace_spec")))))

(defun go-mod-ts-extras--spec-module-path-node (spec-node &optional point-node)
  "Return the module_path node from SPEC-NODE that POINT-NODE falls within.
For require_spec, returns the first (only) module_path.
For replace_spec, returns the second (replacement) module_path if POINT-NODE
is on it, on its version, or after it (i.e. the `=> new' side); returns nil
when POINT-NODE is on the original (first) module_path or its version."
  (let ((type (treesit-node-type spec-node)))
    (cond
     ((equal type "require_spec")
      (let ((mp (treesit-node-child spec-node 0 t)))
        (when (and mp (equal (treesit-node-type mp) "module_path"))
          mp)))
     ((equal type "replace_spec")
      (let ((mp-nodes (treesit-filter-child
                       spec-node
                       (lambda (n) (equal (treesit-node-type n) "module_path")))))
        (when (>= (length mp-nodes) 2)
          (let ((replacement (nth 1 mp-nodes)))
            (when (or (not point-node)
                      (>= (treesit-node-start point-node)
                          (treesit-node-start replacement)))
              replacement)))))
     (t nil))))

(defun go-mod-ts-extras--find-version-after (parent after-node)
  "Return the first version child of PARENT that starts at or after AFTER-NODE.
Returns the node, or nil."
  (catch 'found
    (dolist (child (treesit-node-children parent))
      (when (and (equal (treesit-node-type child) "version")
                 (>= (treesit-node-start child) (treesit-node-end after-node)))
        (throw 'found child)))))

;;; GOPRIVATE glob matching

(defun go-mod-ts-extras--path-match-class-char (pattern i)
  "Read one character class member from PATTERN at index I.
Return (CHAR . NEXT-INDEX), or nil if PATTERN is malformed at I."
  (let ((len (length pattern)))
    (when (< i len)
      (let ((c (aref pattern i)))
        (unless (memq c '(?- ?\]))
          (when (eq c ?\\)
            (setq i (1+ i))
            (if (< i len)
                (setq c (aref pattern i))
              (setq c nil)))
          (when c
            (setq i (1+ i))
            (when (< i len)
              (cons c i))))))))

(defun go-mod-ts-extras--path-match-class (pattern i)
  "Parse a `[...]' class in PATTERN starting at index I.
Return (TOKEN . NEXT-INDEX), or nil if the class is malformed."
  (let ((len (length pattern))
        (j (1+ i))
        (negated nil)
        (ranges nil)
        (done nil)
        (invalid nil))
    (when (and (< j len) (eq (aref pattern j) ?^))
      (setq negated t
            j (1+ j)))
    (while (and (not done) (not invalid))
      (if (and (< j len)
               (eq (aref pattern j) ?\])
               ranges)
          (setq done t
                j (1+ j))
        (let ((lo-result (go-mod-ts-extras--path-match-class-char pattern j)))
          (if (not lo-result)
              (setq invalid t)
            (let ((lo (car lo-result))
                  (hi nil))
              (setq j (cdr lo-result))
              (if (and (< j len) (eq (aref pattern j) ?-))
                  (let ((hi-result
                         (go-mod-ts-extras--path-match-class-char
                          pattern (1+ j))))
                    (if hi-result
                        (setq hi (car hi-result)
                              j (cdr hi-result))
                      (setq invalid t)))
                (setq hi lo))
              (unless invalid
                (push (cons lo hi) ranges)))))))
    (when done
      (cons (list 'class negated (nreverse ranges)) j))))

(defun go-mod-ts-extras--path-match-parse (pattern)
  "Parse PATTERN in Go `path.Match' syntax.
Return (t . CHUNKS), or nil when PATTERN is malformed."
  (let ((i 0)
        (len (length pattern))
        (chunks nil)
        (invalid nil))
    (while (and (< i len) (not invalid))
      (let ((star nil)
            (items nil)
            (chunk-done nil))
        (while (and (< i len) (eq (aref pattern i) ?*))
          (setq star t
                i (1+ i)))
        (while (and (< i len) (not chunk-done) (not invalid))
          (let ((c (aref pattern i)))
            (cond
             ((eq c ?*)
              (setq chunk-done t))
             ((eq c ??)
              (push 'any items)
              (setq i (1+ i)))
             ((eq c ?\\)
              (setq i (1+ i))
              (if (< i len)
                  (progn
                    (push (cons 'literal (aref pattern i)) items)
                    (setq i (1+ i)))
                (setq invalid t)))
             ((eq c ?\[)
              (let ((class (go-mod-ts-extras--path-match-class pattern i)))
                (if class
                    (progn
                      (push (car class) items)
                      (setq i (cdr class)))
                  (setq invalid t))))
             (t
              (push (cons 'literal c) items)
              (setq i (1+ i))))))
        (unless invalid
          (push (cons star (nreverse items)) chunks))))
    (when (not invalid)
      (cons t (nreverse chunks)))))

(defun go-mod-ts-extras--path-match-token-p (token char)
  "Return non-nil when TOKEN matches CHAR."
  (cond
   ((eq token 'any)
    (not (eq char ?/)))
   ((eq (car-safe token) 'literal)
    (eq (cdr token) char))
   ((eq (car-safe token) 'class)
    (let ((negated (nth 1 token))
          (ranges (nth 2 token)))
      (let ((matched (cl-some (lambda (range)
                                (and (<= (car range) char)
                                     (<= char (cdr range))))
                              ranges)))
        (if negated (not matched) matched))))
   (t nil)))

(defun go-mod-ts-extras--path-match-items (items name start)
  "Match ITEMS against NAME starting at START.
Return the index after the matched items, or nil."
  (let ((i start)
        (len (length name))
        (ok t))
    (dolist (token items)
      (when ok
        (if (or (>= i len)
                (not (go-mod-ts-extras--path-match-token-p
                      token (aref name i))))
            (setq ok nil)
          (setq i (1+ i)))))
    (when ok i)))

(defun go-mod-ts-extras--path-match-chunks (chunks name pos)
  "Match CHUNKS against NAME starting at POS.
Return non-nil when all of NAME is consumed."
  (if (null chunks)
      (= pos (length name))
    (let* ((chunk (car chunks))
           (star (car chunk))
           (items (cdr chunk))
           (rest (cdr chunks)))
      (cond
       ((and star (null items))
        (and (null rest)
             (null (cl-position ?/ name :start pos))))
       (star
        (let ((len (length name))
              (i pos)
              (matched nil)
              (done nil))
          (while (and (not matched) (not done))
            (when-let* ((end (go-mod-ts-extras--path-match-items
                              items name i)))
              (when (go-mod-ts-extras--path-match-chunks rest name end)
                (setq matched t)))
            (if (and (< i len) (not (eq (aref name i) ?/)))
                (setq i (1+ i))
              (setq done t)))
          matched))
       (t
        (when-let* ((end (go-mod-ts-extras--path-match-items
                          items name pos)))
          (go-mod-ts-extras--path-match-chunks rest name end)))))))

(defun go-mod-ts-extras--path-match (pattern name)
  "Return non-nil if PATTERN matches NAME in Go `path.Match' syntax.
`*' and `?' do not match `/'; `[...]' supports ranges and negation."
  (when-let* ((parsed (go-mod-ts-extras--path-match-parse pattern)))
    (go-mod-ts-extras--path-match-chunks (cdr parsed) name 0)))

(defun go-mod-ts-extras--path-prefix (target n)
  "Return TARGET truncated to N+1 path elements, or nil if too few."
  (let ((remaining n)
        (i 0)
        (len (length target))
        (prefix target)
        (done nil))
    (while (and (< i len) (not done))
      (when (eq (aref target i) ?/)
        (if (= remaining 0)
            (setq prefix (substring target 0 i)
                  done t)
          (setq remaining (1- remaining))))
      (setq i (1+ i)))
    (when (= remaining 0)
      prefix)))

(defun go-mod-ts-extras--match-prefix-patterns (globs target)
  "Return non-nil if a pattern in comma-separated GLOBS matches TARGET.
Matches Go's `module.MatchPrefixPatterns': each non-empty glob loses one
trailing `/`, then matches the leading path elements of TARGET up to the
glob's slash count plus one."
  (let ((remaining globs)
        (matched nil))
    (while (and remaining (not matched))
      (let* ((comma (cl-position ?\, remaining))
             (glob (if comma (substring remaining 0 comma) remaining)))
        (setq remaining (if comma (substring remaining (1+ comma)) nil))
        (when (and (> (length glob) 0)
                   (eq (aref glob (1- (length glob))) ?/))
          (setq glob (substring glob 0 -1)))
        (when (> (length glob) 0)
          (let ((prefix (go-mod-ts-extras--path-prefix
                         target (cl-count ?/ glob))))
            (when (and prefix
                       (go-mod-ts-extras--path-match glob prefix))
              (setq matched t))))))
    matched))

(defun go-mod-ts-extras--private-p (module-path goprivate)
  "Return non-nil if MODULE-PATH matches a pattern in GOPRIVATE.
GOPRIVATE is a comma-separated list of glob patterns in Go's
`path.Match' syntax, where `*' does not match `/'.  Prefix matching
follows Go's `module.MatchPrefixPatterns'."
  (and goprivate
       (go-mod-ts-extras--match-prefix-patterns goprivate module-path)))

;;; Module URL

(defun go-mod-ts-extras--module-url (module-path version template)
  "Return the pkg.go.dev URL for MODULE-PATH at VERSION using TEMPLATE."
  (format template module-path version))

;;; Module cache path

(defun go-mod-ts-extras--escape-cache-element (s)
  "Return S escaped the way Go's module cache escapes path and version elements.
Go's `module.EscapePath' and `module.EscapeVersion' both run the same
`escapeString': an uppercase ASCII letter becomes `!' followed by its
lowercase form, and every other character passes through.  Neither
doubles `!'; both reject it outright, so a module path or version that
contains one has no cache entry to name.  Pseudo-versions and
`+incompatible' suffixes therefore need no special case."
  (let ((case-fold-search nil))
    (replace-regexp-in-string
     "[A-Z]"
     (lambda (c) (concat "!" (downcase c)))
     s t t)))

(defun go-mod-ts-extras--module-cache-path (module-path version prefix)
  "Return the filesystem path for MODULE-PATH@VERSION under cache PREFIX.
The cache names a module directory `EscapePath(path)@EscapeVersion(version)',
where the escape turns each uppercase letter into `!' plus its lowercase
form, as `go/internal/module' does.  The version element is escaped too,
because Go permits non-semver versions, which may carry uppercase letters.
PREFIX need not end in a slash."
  (concat (file-name-as-directory prefix)
          (go-mod-ts-extras--escape-cache-element module-path)
          "@"
          (go-mod-ts-extras--escape-cache-element version)
          "/"))

;;; Thing-at-point providers

(defun go-mod-ts-extras--active-p ()
  "Return non-nil when the mode can resolve go.mod context at point."
  (and go-mod-ts-extras-mode
       (derived-mode-p 'go-mod-ts-mode)
       (treesit-ready-p 'gomod)))

(defun go-mod-ts-extras--context-at-point ()
  "Return the module context at point as a plist, or nil.
For a module require or replace target, the plist has :kind `require' or
`replace', :module-path, :version, and :module-path-node.
For a local-directory replace target, it has :kind `replace-local',
:file-path, and :file-path-node.  Point on the original side of a replace
spec has no context."
  (when (go-mod-ts-extras--active-p)
    (when-let* ((node (treesit-node-at (point)))
                (spec (go-mod-ts-extras--find-spec-node node)))
      (let ((type (treesit-node-type spec)))
        (if (and (equal type "replace_spec")
                 (equal (treesit-node-type node) "file_path"))
            (list :kind 'replace-local
                  :file-path (treesit-node-text node)
                  :file-path-node node)
          (when-let* ((mp-node (go-mod-ts-extras--spec-module-path-node spec node))
                      (ver-node (go-mod-ts-extras--find-version-after spec mp-node)))
            (list :kind (if (equal type "replace_spec") 'replace 'require)
                  :module-path (treesit-node-text mp-node)
                  :version (treesit-node-text ver-node)
                  :module-path-node mp-node)))))))

(defun go-mod-ts-extras--url-provider ()
  "Return the pkg.go.dev URL for the module path at point.
Returns nil for local replace targets and private modules (matching GOPRIVATE)."
  (when-let* ((context (go-mod-ts-extras--context-at-point))
              (module-path (plist-get context :module-path))
              (policy (go-mod-ts-extras--policy))
              ((not (go-mod-ts-extras--private-p
                     module-path (plist-get policy :goprivate)))))
    (go-mod-ts-extras--module-url
     module-path
     (plist-get context :version)
     (plist-get policy :url-template))))

(defun go-mod-ts-extras--filename-provider ()
  "Return the local file path for the module path at point, or nil.
The path respects Go's module cache escaping (uppercase → !lowercase).
For a replace spec targeting a local directory (`replace a => ./dir'),
returns that directory itself."
  (when-let* ((context (go-mod-ts-extras--context-at-point)))
    (if (eq (plist-get context :kind) 'replace-local)
        (plist-get context :file-path)
      (let ((policy (go-mod-ts-extras--policy)))
        (go-mod-ts-extras--module-cache-path
         (plist-get context :module-path)
         (plist-get context :version)
         (plist-get policy :pkg-file-prefix))))))

(defun go-mod-ts-extras--node-bounds (node)
  "Return (START . END) for NODE."
  (cons (treesit-node-start node)
        (treesit-node-end node)))

(defun go-mod-ts-extras--url-bounds-of-thing-at-point ()
  "Return (START . END) for the module_path under point, or nil."
  (when-let* ((context (go-mod-ts-extras--context-at-point))
              (node (plist-get context :module-path-node)))
    (go-mod-ts-extras--node-bounds node)))

(defun go-mod-ts-extras--filename-bounds-of-thing-at-point ()
  "Return bounds of the module_path or file_path under point, or nil."
  (when-let* ((context (go-mod-ts-extras--context-at-point))
              (node (or (plist-get context :file-path-node)
                        (plist-get context :module-path-node))))
    (go-mod-ts-extras--node-bounds node)))

(defconst go-mod-ts-extras--providers
  '((url
     (value . go-mod-ts-extras--url-provider)
     (bounds . go-mod-ts-extras--url-bounds-of-thing-at-point))
    (filename
     (value . go-mod-ts-extras--filename-provider)
     (bounds . go-mod-ts-extras--filename-bounds-of-thing-at-point)))
  "Thing-at-point providers registered while the mode is enabled.")

(defun go-mod-ts-extras--provider-entries (kind)
  "Return our provider pairs of KIND from `go-mod-ts-extras--providers'."
  (let (entries)
    (dolist (spec go-mod-ts-extras--providers)
      (when-let* ((provider (alist-get kind (cdr spec))))
        (push (cons (car spec) provider) entries)))
    (nreverse entries)))

(defun go-mod-ts-extras--update-provider-alist (variable entries enable)
  "Update buffer-local VARIABLE with our exact provider ENTRIES.
Remove ENTRIES first for idempotency, preserving other providers; add them
when ENABLE is non-nil."
  (let* ((current (symbol-value variable))
         (others (cl-remove-if (lambda (entry) (member entry entries))
                               current))
         (updated (if enable (append entries others) others)))
    (set (make-local-variable variable) updated)))

;;; Minor mode

;;;###autoload
(defun go-mod-ts-extras-browse-at-point ()
  "Open the pkg.go.dev URL for the module path at point in a browser.
No key binds it by default.  Bind it yourself or use
\\[execute-extended-command]."
  (interactive)
  (if-let* ((url (thing-at-point 'url)))
      (browse-url url)
    (user-error "No module URL at point")))

;;;###autoload
(define-minor-mode go-mod-ts-extras-mode
  "Minor mode for go.mod enhancements in `go-mod-ts-mode' buffers.

When enabled, this mode:
  - Underlines module paths in require and replace specs.
  - Makes `thing-at-point' return pkg.go.dev URLs for those paths.
  - Makes `thing-at-point' return local module cache paths."
  :lighter " go.mod+"
  (if go-mod-ts-extras-mode
      (go-mod-ts-extras--enable)
    (go-mod-ts-extras--disable)))

(defun go-mod-ts-extras--register-providers (enable)
  "Install our `thing-at-point' value and bounds providers when ENABLE is non-nil.
Otherwise remove them."
  (go-mod-ts-extras--update-provider-alist
   'thing-at-point-provider-alist
   (go-mod-ts-extras--provider-entries 'value)
   enable)
  (go-mod-ts-extras--update-provider-alist
   'bounds-of-thing-at-point-provider-alist
   (go-mod-ts-extras--provider-entries 'bounds)
   enable))

(defun go-mod-ts-extras--enable ()
  "Register `thing-at-point' providers and treesit font-lock rules."
  (go-mod-ts-extras--register-providers t)
  (go-mod-ts-extras--sync-font-lock))

(defun go-mod-ts-extras--disable ()
  "Unregister `thing-at-point' providers and treesit font-lock rules."
  (go-mod-ts-extras--register-providers nil)
  (go-mod-ts-extras--sync-font-lock))

(provide 'go-mod-ts-extras-mode)
;;; go-mod-ts-extras-mode.el ends here
