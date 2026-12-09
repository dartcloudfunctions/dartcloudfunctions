'use strict'

const { promises: fsp } = require('fs')
const ospath = require('path')

module.exports.register = function () {
  this.once('playbookBuilt', async ({ playbook }) => {
    const expandPath = this.require('@antora/expand-path-helper')

    for (const contentSource of playbook.content.sources) {
      const { url, branches } = contentSource
      if (!url || url.charAt(0) !== '.') continue

      const absdir = expandPath(url, { dot: playbook.dir })
      const dotgit = ospath.join(absdir, '.git')
      const dotgitIsFile = await fsp.stat(dotgit).then((stat) => stat.isFile(), () => false)
      if (!dotgitIsFile) continue

      const worktreeGitdir = await fsp
        .readFile(dotgit, 'utf8')
        .then((contents) => contents.slice(8).trimEnd())
      const worktreeBranch = await fsp
        .readFile(ospath.join(worktreeGitdir, 'HEAD'), 'utf8')
        .then((contents) => contents.trimEnd().replace(/^ref: (?:refs\/heads\/)?/, ''))
      const reldir = ospath.relative(
        playbook.dir,
        await fsp.readFile(ospath.join(worktreeGitdir, 'commondir'), 'utf8').then((contents) => {
          const gitdir = ospath.join(worktreeGitdir, contents.trimEnd())
          return ospath.basename(gitdir) === '.git' ? ospath.dirname(gitdir) : gitdir
        })
      )

      contentSource.url = reldir ? `.${ospath.sep}${reldir}` : '.'
      contentSource.worktrees = true
      if (!branches) continue
      contentSource.branches = (Array.isArray(branches) ? branches : [branches]).map((pattern) =>
        pattern.replaceAll('HEAD', worktreeBranch)
      )
    }
  })
}
