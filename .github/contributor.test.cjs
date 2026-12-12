// Run the workflow bodies themselves with a stateful GitHub test double.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { execFileSync } = require('node:child_process');
const AsyncFunction = (async () => {}).constructor;
function script(suffix, job) {
  const path = '.github/workflows/contributor-process' + suffix + '.yml';
  const body = execFileSync('ruby', ['-ryaml', '-e',
    'puts YAML.load_file(ARGV[0]).fetch("jobs").fetch(ARGV[1]).fetch("steps").first.fetch("with").fetch("script")',
    path, job], { encoding: 'utf8' });
  return new AsyncFunction('github', 'context', 'core', body);
}
const command = script('', 'claim-or-release');
const check = script('-pull-request', 'issue-is-linked-and-claimed');
const repo = {owner: 'Example', repo: 'Project'};
const ada = {login: 'Ada'};
function fixture(initial = {}) {
  const issue = {number: 1, labels: [], assignees: [], state: 'open', ...initial};
  const calls = [], replies = [], reads = [];
  const issues = {
    get({issue_number}) {
      reads.push(issue_number);
      if (issue_number === 404) throw Object.assign(new Error('missing'), {status: 404});
      return {data: structuredClone({...issue, number: issue_number})};
    },
    addAssignees({assignees}) {
      calls.push('assign');
      issue.assignees.push(...assignees.map(login => ({login})));
      return {data: structuredClone(issue)};
    },
    addLabels({labels}) { calls.push('label'); issue.labels.push(...labels); },
    removeAssignees({assignees}) {
      calls.push('unassign');
      issue.assignees = issue.assignees.filter(a => !assignees.includes(a.login));
    },
    removeLabel() { calls.push('unlabel'); issue.labels = []; },
    createComment({body}) { replies.push(body); }
  };
  const repos = {getCollaboratorPermissionLevel: ({username}) =>
    ({data: {permission: username === 'Editor' ? 'write' : 'read'}})};
  const github = {rest: {issues, repos}};
  async function comment(body, login = 'Ada', snapshot = issue) {
    const payload = {issue: structuredClone(snapshot), comment: {
      user: {login}, body, author_association: 'MEMBER'
    }};
    await command(github, {repo, payload});
    return replies.at(-1);
  }
  async function validate(body, login = 'Ada', type = 'User') {
    const payload = {pull_request: {body, user: {login, type}}};
    const summary = {addHeading() {return this}, addRaw() {return this}, write() {}};
    let result;
    await check(github, {repo, payload}, {summary, setFailed: text => result = text, notice: () => result = 'ok'});
    return result;
  }
  return {issue, issues, comment, validate, calls, reads, replies};
}
const claimed = {assignees: [ada], labels: [{name: 'claimed'}]};
const section = '## Issue\r\n';
const failure = message => 'The pull request does not meet the contributor process:\n- ' + message;
const missing = failure('In ## Issue, link a claimed issue with `Closes #N` or `Part of #N`, or give a reason with `No issue:` on one line.');
test('an empty exception cannot consume the next heading', async () => {
  assert.equal(await fixture().validate(section + 'No issue:\n\n## What'), missing);
});
test('missing, hidden, malformed and misplaced inputs', async () => {
  for (const text of [null, '', 'No issue: fix one typo', section + 'No issue:   \t',
    section + '<!-- Closes #1 -->', section + '## What\nNo issue: fix one typo',
    section + 'Closes other/project#1', section + 'Closes #0', section + 'Closes #1a',
    section + 'No issue: <why, in a few words>', section + 'No issue: fix typo']) {
    assert.equal(await fixture(claimed).validate(text), missing, text);
  }
});
test('three words, CRLF, comment removal and bot exemption', async () => {
  assert.equal(await fixture().validate(section + '<!-- text -->\r\nNo issue: fix one typo\r\n## Why', 'Editor'), 'ok');
  assert.equal(await fixture().validate(null, 'dependabot[bot]', 'Bot'), 'ok');
});
test('one, ten distinct, duplicate and eleven references', async () => {
  const f = fixture(claimed);
  assert.equal(await f.validate(section + 'Closes #1. Fixes example/project#1'), 'ok');
  assert.deepEqual(f.reads, [1]);
  const ten = Array.from({length: 10}, (_, i) => 'Part of #' + (i+1)).join('\n');
  assert.equal(await f.validate(section + ten), 'ok');
  assert.deepEqual(f.reads.slice(1), [1,2,3,4,5,6,7,8,9,10]);
  assert.equal(await f.validate(section + ten + '\nCloses #11'), failure('Link at most 10 distinct issues.'));
  assert.equal(f.reads.length, 11);
  assert.equal(await f.validate(section + 'Resolves https://github.com/Example/Project/issues/1'), 'ok');
});
test('an exemption never masks a bad link', async () => {
  for (const [state, message] of [
    [{state: 'closed'}, '#1 is closed.'],
    [{pull_request: {}}, '#1 is a pull request, not an issue.'],
    [{labels: []}, '#1 is not claimed. Comment `/claim` on the issue first.'],
    [{assignees: []}, '#1 is held by nobody, not by @Ada. Ask on the issue, or pick another.'],
    [{assignees: [{login:'Bo'}]}, '#1 is held by @Bo, not by @Ada. Ask on the issue, or pick another.']
  ]) assert.equal(await fixture({...claimed, ...state}).validate(section + 'No issue: fix a typo\nCloses #1'), failure(message));
  assert.equal(await fixture().validate(section + 'Closes #404'), failure('#404 was not found in this repository.'));
});
test('queued claims use live state and a queued release hands off ownership', async () => {
  const f = fixture(), empty = structuredClone(f.issue);
  await f.comment('Ready\r\n /claim ');
  assert.deepEqual(f.issue.assignees, [ada]);
  assert.deepEqual(f.issue.labels, ['claimed']);
  const held = structuredClone(f.issue);
  await f.comment('/claim', 'Bo', empty);
  assert.deepEqual(f.calls, ['assign','label']);
  await f.comment('/release', 'Ada', empty);
  assert.deepEqual(f.issue.assignees, []);
  assert.deepEqual(f.issue.labels, []);
  await f.comment('/claim', 'Bo', held);
  assert.deepEqual(f.issue.assignees, [{login:'Bo'}]);
  assert.deepEqual(f.issue.labels, ['claimed']);
});
test('interrupted label write, retry, duplicate, then interrupted release and retry', async () => {
  const f = fixture(), {addLabels, removeAssignees} = f.issues;
  const interrupt = () => {throw new Error('interrupted')};
  f.issues.addLabels = interrupt;
  await assert.rejects(f.comment('/claim'), /^Error: interrupted$/);
  assert.deepEqual(f.issue.assignees, [ada]);
  assert.deepEqual(f.issue.labels, []);
  f.issues.addLabels = addLabels;
  await f.comment('/claim');
  await f.comment('/claim');
  assert.deepEqual(f.calls, ['assign','label']);
  f.issues.removeAssignees = interrupt;
  await assert.rejects(f.comment('/release'), /^Error: interrupted$/);
  assert.deepEqual(f.issue.labels, []);
  assert.deepEqual(f.issue.assignees, [ada]);
  f.issues.removeAssignees = removeAssignees;
  await f.comment('/release');
  assert.deepEqual(f.issue.assignees, []);
});
test('read-only member cannot release another holder, writer can', async () => {
  const f = fixture({...claimed});
  assert.equal(await f.comment('/release-all', 'Bo'), '@Bo only maintainers with write access can release all holders.');
  assert.deepEqual(f.calls, []);
  await f.comment('/release-all', 'Editor');
  assert.deepEqual(f.calls, ['unlabel','unassign']);
});
test('one co-holder leaves the other claim intact', async () => {
  const f = fixture({...claimed, assignees: [ada, {login:'Bo'}]});
  await f.comment('/release');
  assert.deepEqual(f.issue.assignees, [{login:'Bo'}]);
  assert.deepEqual(f.issue.labels, [{name:'claimed'}]);
});
test('closed, reserved, ambiguous, absent and embedded commands', async () => {
  const f = fixture({state:'closed'});
  assert.equal(await f.comment('/claim'), '@Ada this issue is closed, so it cannot be claimed.');
  f.issue.state = 'open';
  for (const body of ['', 'please /claim', '/claim extra', '/claim\n/release']) await f.comment(body);
  f.issue.labels.push('claimed');
  await f.comment('/claim');
  assert.deepEqual(f.calls, []);
});
test('silent write failures never report success', async () => {
  const f = fixture();
  f.issues.addAssignees = () => ({data:f.issue});
  assert.equal(await f.comment('/claim'), '@Ada GitHub did not assign you. Ask a maintainer for help.');
  assert.deepEqual(f.issue.labels, []);
  const g = fixture();
  g.issues.addLabels = () => {};
  await assert.rejects(g.comment('/claim'), /^Error: Claim incomplete. Retry \/claim\.$/);
  assert.deepEqual(g.replies, []);
  const h = fixture({...claimed});
  h.issues.removeAssignees = () => {};
  await assert.rejects(h.comment('/release'), /^Error: Release incomplete. Retry \/release\.$/);
  assert.deepEqual(h.replies, []);
});
test('preserve a service failure and reject an unsafe number', async () => {
  const f = fixture(claimed);
  f.issues.get = () => { throw new Error('service unavailable'); };
  await assert.rejects(f.validate(section + 'Fixes #1'), /^Error: service unavailable$/);
  assert.equal(await f.validate(section + 'Closes #9007199254740992'), 'Invalid issue number.');
  assert.equal(await fixture(claimed).validate(section + 'Closes #9007199254740991'), 'ok');
});
test('label-only reservation requires a maintainer and an empty release does nothing', async () => {
  const f = fixture({labels:['claimed']});
  await f.comment('/claim');
  assert.deepEqual(f.calls, []);
  await f.comment('/release-all', 'Editor');
  assert.deepEqual(f.issue.labels, []);
  assert.equal(await f.comment('/release-all', 'Editor'), 'Nobody holds this issue.');
  assert.deepEqual(f.calls, ['unlabel']);
});

test('an exception needs write permission and cannot conceal a link in another section', async () => {
  const reason = section + 'No issue: fix one typo';
  assert.equal(await fixture().validate(reason), 'Only a maintainer with write access can request an exception. Link a claimed issue.');
  assert.equal(await fixture().validate(reason, 'Editor'), 'ok');
  assert.equal(await fixture().validate(reason + '\n## What\nCloses #1', 'Editor'),
    failure('#1 is not claimed. Comment `/claim` on the issue first.'));
});
test('a concurrent manual assignment cannot produce a success reply', async () => {
  const f = fixture();
  const add = f.issues.addAssignees;
  f.issues.addAssignees = args => {
    f.issue.assignees.push({login:'Bo'});
    return add(args);
  };
  await assert.rejects(f.comment('/claim'), /^Error: Claim incomplete. Retry \/claim\.$/);
  assert.deepEqual(f.replies, []);
  assert.deepEqual(f.issue.labels, []);
  for (const login of ['Ada', 'Bo']) {
    assert.equal(await f.validate(section + 'Closes #1', login), failure('#1 is not claimed. Comment `/claim` on the issue first.'));
  }
  assert.equal(await f.comment('/claim'), 'Multiple assignees. Ask a maintainer to reconcile the claim.');
});
test('claim commands queue per issue', () => {
  const group = execFileSync('ruby', ['-ryaml', '-rjson', '-e',
    'puts JSON.generate(YAML.load_file(ARGV[0])["jobs"]["claim-or-release"]["concurrency"])',
    '.github/workflows/contributor-process.yml']);
  assert.equal(JSON.parse(group).queue, 'max');
  assert.match(JSON.parse(group).group, /github\.event\.issue\.number/);
});

test('a silent label removal failure preserves the right to retry', async () => {
  const f = fixture({...claimed});
  const remove = f.issues.removeLabel;
  f.issues.removeLabel = () => {};
  await assert.rejects(f.comment('/release'), /^Error: Release incomplete. Retry \/release\.$/);
  assert.deepEqual(f.issue.assignees, [ada]);
  assert.deepEqual(f.issue.labels, [{name:'claimed'}]);
  assert.deepEqual(f.replies, []);
  f.issues.removeLabel = remove;
  await f.comment('/release');
  assert.deepEqual(f.issue.assignees, []);
  assert.deepEqual(f.issue.labels, []);
});
test('repeated issue sections cannot conceal another reference', async () => {
  const body = section + 'No issue: fix one typo\n' + section + 'Closes #404';
  assert.equal(await fixture().validate(body), 'Use one ## Issue section.');
});

test('duplicate or mixed commands leave assignments and labels unchanged', async () => {
  for (const [initial, body] of [[{}, '/claim\n/claim'], [claimed, '/release\n/release'],
    [claimed, '/release-all\n/release-all'], [claimed, '/claim\n/release']]) {
    const f = fixture(initial);
    const before = structuredClone(f.issue);
    assert.equal(await f.comment(body), 'Use exactly one command per comment.');
    assert.deepEqual(f.issue, before);
    assert.deepEqual(f.calls, []);
  }
});
test('retry after a lost reply cannot turn self-release into administrative release', async () => {
  const f = fixture({...claimed, assignees: [ada, {login:'Editor'}]});
  const send = f.issues.createComment;
  f.issues.createComment = () => { throw new Error('reply lost'); };
  await assert.rejects(f.comment('/release', 'Editor'), /^Error: reply lost$/);
  assert.deepEqual(f.issue.assignees, [ada]);
  assert.deepEqual(f.issue.labels, [{name:'claimed'}]);
  f.issues.createComment = send;
  assert.equal(await f.comment('/release', 'Editor'), '@Editor you do not hold this issue. Nothing changed.');
  assert.deepEqual(f.calls, ['unassign']);
  assert.deepEqual(f.issue.assignees, [ada]);
  assert.deepEqual(f.issue.labels, [{name:'claimed'}]);
});
test('a repeated section cannot hide another holder or an eleventh issue', async () => {
  const ten = Array.from({length:10}, (_, i) => 'Closes #' + (i+1)).join('\n');
  for (const first of ['No issue: fix a typo', ten]) {
    const f = fixture({...claimed, assignees: [{login:'Bo'}]});
    assert.equal(await f.validate(section + first + '\n' + section + 'Closes #11'), 'Use one ## Issue section.');
    assert.deepEqual(f.reads, []);
  }
});
test('only an explicit writer override can release everyone', async () => {
  const f = fixture({...claimed, assignees: [ada, {login:'Bo'}]});
  assert.equal(await f.comment('/release-all'), '@Ada only maintainers with write access can release all holders.');
  assert.deepEqual(f.calls, []);
  assert.equal(await f.comment('/release-all', 'Editor'), 'Released by @Editor.');
  assert.deepEqual(f.issue.assignees, []);
  assert.deepEqual(f.issue.labels, []);
});

test('ambiguous ownership cannot qualify either author until reconciled', async () => {
  const f = fixture({...claimed, assignees: [ada, {login:'Bo'}]});
  const expected = failure('#1 has multiple assignees. Ask a maintainer to reconcile the claim.');
  assert.equal(await f.validate(section + 'Closes #1'), expected);
  assert.equal(await f.validate(section + 'Closes #1', 'Bo'), expected);
  await f.comment('/release', 'Bo');
  assert.equal(await f.validate(section + 'Closes #1'), 'ok');
});

test('a valid reference elsewhere cannot supply a missing or empty Issue section', async () => {
  for (const prefix of ['', section]) {
    assert.equal(await fixture(claimed).validate(prefix + '## What\nCloses #1'), missing);
  }
  const f = fixture(claimed);
  assert.equal(await f.validate(section + 'Closes #1\n## What\nPart of #404'), failure('#404 was not found in this repository.'));
  assert.deepEqual(f.reads, [1,404]);
});

test('three queued commands preserve the release between the claims', async () => {
  const f = fixture(), snapshot = structuredClone(f.issue);
  await f.comment('/claim', 'Ada', snapshot);
  assert.deepEqual(f.issue.assignees, [ada]);
  await f.comment('/release', 'Ada', snapshot);
  assert.deepEqual(f.issue.assignees, []);
  assert.deepEqual(f.issue.labels, []);
  await f.comment('/claim', 'Bo', snapshot);
  assert.deepEqual(f.issue.assignees, [{login:'Bo'}]);
  assert.deepEqual(f.issue.labels, ['claimed']);
  assert.deepEqual(f.calls, ['assign','label','unlabel','unassign','assign','label']);
});
