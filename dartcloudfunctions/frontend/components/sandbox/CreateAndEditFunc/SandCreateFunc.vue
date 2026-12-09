<template>
  <div class="container mx-auto px-4">

    <!-- Step 1 -->
    <SandFuncStepOne
      v-if="currentStep === 'stepOne'"
      @goToStepTwo="currentStep = 'stepTwo'"
    />

    <!-- Step 2 -->
    <SandFuncStepTwo
      v-if="currentStep === 'stepTwo'"
      @goBack="currentStep = 'stepOne'"
      @goToStepThree="currentStep = 'stepThree'"
    />

    <!-- Step 3 -->
    <SandFuncStepThree
      v-if="currentStep === 'stepThree'"
      @goBack="currentStep = 'stepTwo'"
      @goToStepFour="currentStep = 'stepFour'"
    />

    <!-- Step 4 -->
    <SandFuncStepFour
      v-if="currentStep === 'stepFour'"
      @goBack="currentStep = 'stepThree'"
    />

  </div>
</template>

<script>
import SandFuncStepOne from "./SandFuncStepOne.vue"
import SandFuncStepTwo from "./SandFuncStepTwo.vue"
import SandFuncStepThree from "./SandFuncStepThree.vue"
import SandFuncStepFour from "./SandFuncStepFour.vue"

export default {
  components: {
    SandFuncStepOne,
    SandFuncStepTwo,
    SandFuncStepThree,
    SandFuncStepFour,
  },
  data() {
    return {
      currentStep: "stepOne"
    }
  }
}
</script>