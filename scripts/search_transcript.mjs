import fs from 'node:fs';

const transcript = 'C:\\Users\\user\\.gemini\\antigravity\\brain\\9300fd7d-0ed7-407e-b80a-02bfe6e44d4f\\.system_generated\\logs\\transcript.jsonl';
if (fs.existsSync(transcript)) {
  const content = fs.readFileSync(transcript, 'utf-8');
  const matches = [];
  const lines = content.split('\n');
  lines.forEach((l, idx) => {
    if (/resend|smtp|sendgrid|mailgun|postmark|brevo/i.test(l)) {
      matches.push({ line: idx + 1, snippet: l.slice(0, 300) });
    }
  });
  console.log(`Found ${matches.length} matches in transcript:`);
  matches.slice(0, 10).forEach(m => console.log(m));
} else {
  console.log('No transcript file found');
}
