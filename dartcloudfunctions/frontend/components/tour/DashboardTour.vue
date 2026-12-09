<script setup>
import { onMounted } from 'vue'
import Shepherd from 'shepherd.js'
import { useNuxtApp } from '#app'
import { getAuth } from 'firebase/auth'

//
const { $api } = useNuxtApp()
const api = $api



const userId = localStorage.getItem('userUID')
console.log('👤 Tour User ID:', userId)

// const tourKey = 'dashboard_onboarding'

let tour = null

const completeTour = async () => {
    try {
        await api.put(`/users/${userId}/tour-status`, {
            completed: true,
            completed_at: new Date().toISOString()
        })
    } catch (e) {
        console.error('Failed to update tour status', e)
    } finally {
        tour.cancel()
    }
}


const startTour = () => {
    tour = new Shepherd.Tour({
        useModalOverlay: true,
        defaultStepOptions: {
            cancelIcon: { enabled: true },
            scrollTo: { behavior: 'smooth', block: 'center' },
            classes: 'dcf-shepherd',
        }
    })


    const bind = (fn) => {
        setTimeout(() => {
            const step = tour.getCurrentStep()
            const el = step?.getElement()
            if (el) fn(el)
        }, 0)
    }



    /* Steps will be added here next */
    // 0. Welcome
    tour.addStep({
        id: 'welcome',
        title: `
            <div class="dcf-tour-header">
                <img src="/icons/DCFColored.svg" class="dcf-tour-logo" />
                <div class="dcf-tour-title-wrap">
                <div class="dcf-tour-product">Welcome to DartCloud Functions</div>
                </div>
            </div>
            `,
        text: `
            <p class="dcf-tour-text">
                This guided walkthrough will help you quickly understand your dashboard,
                create your first cloud function, and manage deployments with confidence.
            </p>
            `,

        attachTo: null,
        modalOverlayOpeningPadding: 8,
        classes: 'dcf-shepherd',
        buttons: [
            {
                text: "Don't show again",
                classes: 'shepherd-button-secondary',
                action() {
                    completeTour()   // marks completed + closes tour
                }
            },
            {
                text: 'Start Tour',
                classes: 'shepherd-button-primary',
                action() {
                    return this.next()
                }
            }
        ]
    })


    // 1. Dashboard Overview
    tour.addStep({
        id: 'dashboard-metrics',
        title: 'Dashboard Overview',
        text: 'Here you can see Total Functions, Deployed Functions, Invocations and Alerts.',
        attachTo: {
            element: '[data-tour="dashboard-metrics"]',
            on: 'bottom'
        },
        buttons: [
            {
                text: 'Back',
                classes: 'shepherd-button-secondary',
                action() { return this.back() }
            },
            {
                text: 'Next',
                classes: 'shepherd-button-primary',
                action() { return this.next() }
            }
        ]

    })

    // 2. Create Project
    tour.addStep({
        id: 'project-selector',
        title: 'Create or Select a Project',
        text: 'Start by creating or selecting a project from here.',
        attachTo: {
            element: '[data-tour="project-selector"]',
            on: 'bottom'
        },
        buttons: [
            {
                text: 'Back',
                classes: 'shepherd-button-secondary',
                action() { return this.back() }
            },
            {
                text: 'Next',
                classes: 'shepherd-button-primary',
                action() { return this.next() }
            }
        ]

    })

    // 3. Sidebar Navigation
    tour.addStep({
        id: 'sidebar-nav',
        title: 'Sidebar Navigation',
        text: 'Use this sidebar to move between different sections.',
        attachTo: {
            element: '[data-tour="sidebar-nav"]',
            on: 'right'
        },
        buttons: [
            {
                text: 'Back',
                classes: 'shepherd-button-secondary',
                action() { return this.back() }
            },
            {
                text: 'Next',
                classes: 'shepherd-button-primary',
                action() { return this.next() }
            }]

    })

    // 4. Functions Tab
    tour.addStep({
        id: 'sidebar-functions',
        title: 'Functions',
        text: 'All your deployed and draft functions live here.',
        attachTo: {
            element: '[data-tour="sidebar-functions"]',
            on: 'right'
        },
        buttons: [
            {
                text: 'Back',
                classes: 'shepherd-button-secondary',
                action() {
                    tour.back()
                }
            },
            {
                text: 'Next',
                classes: 'shepherd-button-primary',
                action() {
                    // switch tab first
                    if (window.__goToFunctionsTab) {
                        window.__goToFunctionsTab()
                    }

                    // wait for DOM + then move tour
                    setTimeout(() => {
                        tour.next()
                    }, 400)
                }
            }
        ]

    })


    // 5. Create Function
    tour.addStep({
        id: 'create-function',
        title: 'Create a Function',
        text: 'Click here to create a new cloud function.',
        attachTo: {
            element: '[data-tour="create-function-btn"]',
            on: 'left'
        },
        beforeShowPromise() {
            return new Promise((resolve) => {
                // Force switch to Functions tab
                window.__goToFunctionsTab?.()

                // Wait one render cycle + small delay
                requestAnimationFrame(() => {
                    setTimeout(() => {
                        resolve()
                    }, 300)
                })
            })
        },
        buttons: [
            {
                text: 'Back',
                classes: 'shepherd-button-secondary',
                action: () => tour.back()
            },
            {
                text: 'Next',
                classes: 'shepherd-button-primary',
                action: () => tour.next()
            }
        ]
    })




    // 6. Settings
    tour.addStep({
        id: 'sidebar-settings',
        title: 'Settings',
        text: 'Manage your account and environment settings here.',
        attachTo: {
            element: '[data-tour="sidebar-settings"]',
            on: 'right'
        },
        buttons: [
            {
                text: 'Back',
                classes: 'shepherd-button-secondary',
                action() { return this.back() }
            },
            {
                text: 'Next',
                classes: 'shepherd-button-primary',
                action() { return this.next() }
            }
        ]

    })

    // 7. Final
    tour.addStep({
        id: 'complete',
        title: 'You’re Ready To Go!',
        text: `
    <p class="mt-2 text-gray-600">
      That’s the tour! You’re all set to start building and deploying
      serverless functions with confidence.
    </p>
  `,
        attachTo: null,
        modalOverlayOpeningPadding: 8,
        classes: 'shepherd-theme-arrows',
        buttons: [
            {
                text: 'Explore Dashboard',
                classes: 'shepherd-button-primary',
                action() {
                    completeTour()
                }
            }
        ]
    })


    tour.start()
}

onMounted(async () => {
    const auth = getAuth()

    const user = await new Promise((resolve) => {
        const unsubscribe = auth.onAuthStateChanged((user) => {
            unsubscribe()
            resolve(user)
        })
    })

    if (!user) {
        console.error('No user found')
        return
    }

    const token = await user.getIdToken()

    const res = await api.get(`/users/${userId}/tour-status`, {
        headers: {
            Authorization: `Bearer ${token}`
        }
    })

    if (!res.data.completed) {
        startTour()
    }
})


</script>

<template>
    <div class="hidden"></div>
</template>


<style>
/* Overlay */
.shepherd-modal-overlay-container {
  background: rgba(17, 24, 39, 0.55);
  backdrop-filter: blur(2px);
}

/* Main Card */
.dcf-shepherd.shepherd-element {
  border-radius: 16px;
  box-shadow: 0 20px 60px rgba(0, 0, 0, 0.25);
  font-family: Inter, system-ui, -apple-system, BlinkMacSystemFont, sans-serif;
  border: 1px solid #e5e7eb;
  overflow: hidden;
}

/* Header */
.dcf-shepherd .shepherd-header {
  background: linear-gradient(135deg, #f8fafc, #eef2ff);
  border-radius: 16px 16px 0 0;
  padding: 16px 20px;
  display: flex;
  align-items: center;
  gap: 10px;
  font-weight: 600;
  color: #111827;
}

/* Logo in header */
.dcf-tour-logo {
  height: 28px;
}

/* Title */
.dcf-tour-title {
  font-size: 18px;
  font-weight: 600;
  color: #111827;
}

/* Close (X) icon */
.shepherd-cancel-icon {
  margin-left: auto;
  color: #6b7280;
  font-size: 22px;
  transition: color 0.2s ease;
}
.shepherd-cancel-icon:hover {
  color: #111827;
}

/* Body */
.dcf-shepherd .shepherd-text {
  padding: 18px 20px;
  color: #374151;
  line-height: 1.6;
  font-size: 15px;
}

/* Footer */
.dcf-shepherd .shepherd-footer {
  padding: 16px 20px;
  display: flex;
  justify-content: flex-end;
  gap: 12px;
  border-top: 1px solid #e5e7eb;
}

/* Primary Button */
.dcf-shepherd .shepherd-button-primary {
  background: #42489E;
  color: white;
  border-radius: 10px;
  padding: 10px 18px;
  border: none;
  font-weight: 600;
  transition: all 0.2s ease;
}

.dcf-shepherd .shepherd-button-primary:hover {
  background: #353b86;
  transform: translateY(-1px);
}

/* Secondary Button */
.dcf-shepherd .shepherd-button-secondary {
  background: white;
  border: 1px solid #d1d5db;
  color: #374151;
  border-radius: 10px;
  padding: 10px 18px;
  font-weight: 500;
}

.dcf-shepherd .shepherd-button-secondary:hover {
  background: #f9fafb;
}

/* Arrow */
.dcf-shepherd .shepherd-arrow:before {
  background: white;
}

/* Highlight glow */
.shepherd-target.shepherd-enabled {
  box-shadow: 0 0 0 4px rgba(66, 72, 158, 0.35) !important;
  border-radius: 8px;
}

</style>
