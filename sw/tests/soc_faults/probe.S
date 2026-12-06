// Single accesses for soc_faults.c, so the faulting instruction is known and nothing else runs
// between it and the handler. A load that faults leaves a0 as it was (the address): the core
// writes no register for it.
  .section .text
  .globl probe_load, probe_load_b, probe_store, probe_store_b, probe_fetch

probe_load:            // a0: address -> the word
  lw   a0, 0(a0)
  ret

probe_load_b:          // a0: address -> the byte, sign-extended
  lb   a0, 0(a0)
  ret

probe_store:           // a0: address, a1: word
  sw   a1, 0(a0)
  ret

probe_store_b:         // a0: address, a1: byte
  sb   a1, 0(a0)
  ret

// a0: address to jump to. The fetch faults there; the handler resumes at fault_resume, label 1,
// and ra still holds the caller.
probe_fetch:
  la   t0, 1f
  la   t1, fault_resume
  sw   t0, 0(t1)
  jr   a0
1:
  ret
