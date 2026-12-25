# Information on Helping To Improve External Data

Remember that these requests are outside the scope of the ruby-advisory-db repo.

Here are the different sources of information this repo usually uses and how to request a change if needed.

## GENERAL

### CVE verification

- Missing CVE number (also just "reserved" CVE with no details)
  - A CVE is optional. Check the advisory's identifiers, not only its URL;
    GitHub can list a CVE for a GHSA whose URL contains only the GHSA ID.
  - Simple workflow:
    ```text
    If the advisory has no CVE
        Then omit `cve:` (note `No CVE in advisory` when useful).
    Else
        Then check NVD (https://nvd.nist.gov/vuln/detail/CVE-...), cve.org
             (https://www.cve.org/CVERecord?id=CVE-...), or CVE Services
             (https://cveawg.mitre.org/api/cve-id/CVE-...).
        If the CVE is published or reserved
            Then set `cve:`, add the evidence URL to `related.url`, and record
                 findings in `notes`.
        Else (unverified)
            Then omit `cve:` on a GHSA-named record and record the candidate
                 plus lookup results in `notes`.
    ```
  - A verified CVE-only advisory does not need a GHSA. A valid GHSA-only entry
    may be added while CVE checks are pending.
  - For an existing `CVE-*.yml` whose ID is unverified or rejected, keep the
    file and `cve:` pending, or rename to a verified `GHSA-*.yml` and update
    `url:` in the same change. Remove an advisory only when withdrawn with no
    active GHSA (for example #777).
  - Sync fills missing `cve:` without verifying it and preserves stale notes;
    verify new/changed CVE fields and reconcile `notes:`/`related.url` before
    opening a sync PR (for example `gems/actionmailbox/GHSA-5957-c7qm-m469.yml`
    lists `CVE-2026-126068`, which is published).
  - Renaming `CVE-*` to `GHSA-*`: update `url:`, add the old path to
    [rad-ignores.sh](../lib/rad-ignores.sh) if superseded/duplicated, and
    remove any `rm -f` for the new path so sync does not delete it.
- Missing GHSA number
  - Google GHSA number, check [GHSA](https://github.com/advisories) web site.
- Missing patch release
  - See [repo](https://github.com/rubysec/ruby-advisory-db) README on policy.
- Have only project-specific data (announcement, blog, CHANGELOG, Release notes) about advisory
  - Google for more information. Try to contact developer privately.
- To exclude duplicate, superseded, disputed, or withdrawn advisories, create a
  PR to add them to
  [file](../lib/rad-ignores.sh);
  it deletes every listed path.
- GHSA filenames are preferred when a GHSA is available. Keep the GHSA
  filename even when GitHub also supplies a CVE, and add any CVE-named sync
  duplicate to `lib/rad-ignores.sh`.
- Keep distinct CVE and GHSA identifiers as separate records unless they are
  true aliases of the same condition; use `related.cve` and `related.ghsa` for
  aliases.

## GEMS

- PR: To change a specific **GHSA rubygems-related** advisory, go to [GHSA](https://github.com/advisories) and search for the  specific advisory. Scroll down to the bottom of web page and  click on `See something to contribute?` link. This will open a page where you can edit the advisory and create
  a GHSA PR.

  - EXAMPLE:
    - https://github.com/github/advisory-database/pull/7717 (open)
    - https://github.com/github/advisory-database/issues/7296 (open)
    - https://github.com/github/advisory-database/issues/1796 (gave up)

- To create a **new GHSA rubygems-advisory**, go to [HERE](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/fix-reported-vulnerabilities/creating-a-repository-security-advisory) and follow their instructions.

- To change something on the **https://nvd.nist.gov/vuln/detail** web site, currently not known but you can read more at [HERE](https://nvd.nist.gov/general/cve-process).

- To change something on **https://www.cve.org** as Non-CNA, got [HERE](https://www.cve.org/ReportRequest/ReportRequestForNonCNAs) and follows their directions.

- To change something with **osvdb** advisory, the Open Sourced Vulnerability Database (OSVDB) was permanently shut down in 2016 and is no longer active or hosted online. Try to see if there is a GHSA or CVE reference that that vulnerability.

## RUBIES (ruby, jruby, mruby, rubinius/rbx, etc)

- For specific GHSA ruby-related unreviewed advisory change, go to https://github.com/advisories?query=type%3Aunreviewed
  and search for the specific advisory. Scroll down to the  bottom of web page and click on "See something to contribute?" link. This will open a page where you can edit the advisory and create a GHSA PR.

- For changes on Ruby web site, go https://github.com/ruby/www.ruby-lang.org and follow:
  - [Quick Fixes](https://github.com/ruby/www.ruby-lang.org/blob/master/README.md#quick-fixes)
  - [Making Changes](https://github.com/ruby/www.ruby-lang.org/blob/master/README.md#making-changes)

- To add additional GHSA `ecosystem`, such for `RubyNotGem` advisories, create GHSA and osv-schema issues and/or PRs. See examples below:
  - EXAMPLES
    - https://github.com/ossf/osv-schema/pull/515 (assigned to @another-rex/gave up)
    - https://github.com/ossf/osv-schema/issues/123 (gave up)
    - https://github.com/github/advisory-database/issues/1796 (gave up)
    - https://github.com/github/advisory-database/issues/6676 (gave up)

Feel free to **suggest more scenarios to add or better words/etc to improve existing scenarios.**
