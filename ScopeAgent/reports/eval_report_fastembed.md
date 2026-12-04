# Evaluation report

| Metric | Value |
|---|---|
| Extraction accuracy | 100.0% (41 checks) |
| False risks on clean contract | 0 |
| Amendment correctness | 100.0% (18 checks) |
| Retrieval precision@5 | 44.2% |
| Retrieval recall@5 | 100.0% |
| Retrieval MRR | 0.958 |
| Citation verbatim rate | 100.0% (174 quotes) |
| Unsupported-number rate | 0.0% |
| LLM cost | $0.00 (0 calls) |

| Endpoint | n | p50 ms | p95 ms |
|---|---|---|---|
| analyze | 2 | 3826.6 | 7586.7 |
| input_process | 2 | 23.6 | 26.6 |
| propose | 1 | 80.3 | 80.3 |
| query | 12 | 11.9 | 17.1 |

## Retrieval per question

| Question | P@k | R@k | RR | Top results |
|---|---|---|---|---|
| What is the installation price? | 0.20 | 1.00 | 1.00 | 4.2, 4.1, 4.3 |
| When is the deadline for final completion of the works? | 0.20 | 1.00 | 1.00 | 5.4, 1.2, 5.1 |
| What happens if the contractor finishes late? | 0.20 | 1.00 | 1.00 | 6.1, 12.1, 7.1 |
| How can either party end the agreement? | 0.40 | 1.00 | 1.00 | 9.1, 9.2, 10.1 |
| How long is workmanship guaranteed? | 0.50 | 1.00 | 1.00 | 7.1, 7.2 |
| Which work is not included in the scope? | 0.20 | 1.00 | 0.50 | 2.3, 3.1, 2.2 |
| Who must sign off on a change order? | 0.50 | 1.00 | 1.00 | 8.1, 8.2, None |
| Which state's law governs the agreement? | 0.20 | 1.00 | 1.00 | 11.1, None, 9.1 |
| How are disagreements between the parties settled? | 0.50 | 1.00 | 1.00 | 10.1, 10.2, 9.1 |
| Within how many days must invoices be paid? | 0.40 | 1.00 | 1.00 | 4.6, 4.4, 4.3 |
| What did the customer say in the voice note about the delivery deadline? | 1.00 | 1.00 | 1.00 | voice_note, voice_note, voice_note |
| What does the revised quotation charge for electrical maintenance? | 1.00 | 1.00 | 1.00 | quotation, quotation, quotation |
