import glob, json, os, sys, time
time.sleep(15)
folder = os.path.expanduser('~/Library/Logs/DiagnosticReports')
for path in sorted(glob.glob(folder + '/*.ips'), key=os.path.getmtime)[-1:]:
    text = open(path).read(); head, body = text.split('\n', 1); report = json.loads(body)
    images = [i.get('name') for i in report['usedImages']]
    def show(frames, most=70):
        for f in frames[:most]: print('   ', images[f['imageIndex']], f.get('symbol', hex(f['imageOffset'])), f.get('sourceFile', ''), f.get('sourceLine', ''))
    print(path); print(report.get('exception'), report.get('termination')); print(json.dumps(report.get('asi'), indent=1))
    print('exception reason', report.get('exceptionReason')); print('last exception'); show(report.get('lastExceptionBacktrace', []))
    print('thread'); show(next(t for t in report['threads'] if t.get('triggered'))['frames'])
