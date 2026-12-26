/* SPDX-License-Identifier: GPL-2.0+ */
/*
 * Minimal RCU-tasks-trace API compatibility for the Android 17 BPF backport.
 *
 * Blooming 5.4.302 does not carry the Linux 5.8+ Tasks Trace RCU
 * implementation.  The backported BPF core refers to its API, so provide the
 * small subset it uses on top of regular RCU.  Sleepable BPF programs do not
 * get the full Tasks Trace RCU grace-period semantics, but the API is
 * available and the normal, non-sleepable BPF paths remain RCU-protected.
 */

#ifndef __LINUX_RCUPDATE_TRACE_H
#define __LINUX_RCUPDATE_TRACE_H

#include <linux/rcupdate.h>

static inline void rcu_read_lock_trace(void)
{
	rcu_read_lock();
}

static inline void rcu_read_unlock_trace(void)
{
	rcu_read_unlock();
}

static inline int rcu_read_lock_trace_held(void)
{
	return rcu_read_lock_held();
}

static inline void call_rcu_tasks_trace(struct rcu_head *head,
					rcu_callback_t func)
{
	call_rcu(head, func);
}

#endif /* __LINUX_RCUPDATE_TRACE_H */
