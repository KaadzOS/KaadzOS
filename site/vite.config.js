import { readFileSync } from 'node:fs';
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// The release facts on both pages come from release.json, so a tag only has to
// update one file. The build fails if a token has no value: a typo cannot ship
// as a literal {{PLACEHOLDER}} in the page text.
function releaseFacts() {
  const facts = JSON.parse(
    readFileSync(new URL('./release.json', import.meta.url), 'utf8')
  );
  const tokens = {
    '{{RELEASE_VERSION}}': facts.version,
    '{{RELEASE_TAG}}': `v${facts.version}`,
    '{{RELEASE_DATE}}': facts.date,
    '{{RELEASE_DATE_SHORT}}': facts.dateShort,
    '{{RELEASE_DATE_LONG}}': facts.dateLong,
    '{{VERIFIED_DATE}}': facts.verifiedDate,
    '{{SHOT_DATE}}': facts.shotDate,
    '{{SHA256}}': facts.sha256,
    '{{SHA256_SHORT}}': `${facts.sha256.slice(0, 8)}…${facts.sha256.slice(-5)}`,
    '{{JOBS}}': `${facts.jobsPassed} / ${facts.jobsTotal}`,
    '{{SIZE}}': facts.size
  };
  return {
    name: 'kaadzos-release-facts',
    transformIndexHtml(html) {
      let out = html;
      for (const [token, value] of Object.entries(tokens)) {
        out = out.split(token).join(value);
      }
      const left = out.match(/\{\{[A-Z0-9_]+\}\}/);
      if (left) {
        this.error(`unknown release token ${left[0]} (check site/release.json)`);
      }
      return out;
    }
  };
}

export default defineConfig({
  plugins: [react(), releaseFacts()],
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    rollupOptions: {
      input: {
        main: 'index.html',
        docs: 'docs/index.html'
      }
    }
  }
});
