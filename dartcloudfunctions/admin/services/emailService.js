export async function handleEnterpriseFormSubmit(formData, router, brevoApiKey) {
  const data = {
    sender: { email: 'verified-sender@example.com', name: 'Your Company' },
    to: [{ email: 'developers@aortem.io', name: 'Aortem Dev Team' }],
    replyTo: { email: formData.email, name: formData.fullName },
    subject: 'Enterprise Contact Form Submission',
    htmlContent: `
      <h2>New enterprise form submission</h2>
      <p><strong>Full Name:</strong> ${formData.fullName}</p>
      <p><strong>Organization:</strong> ${formData.organization}</p>
      <p><strong>Email:</strong> ${formData.email}</p>
      <p><strong>Telephone:</strong> ${formData.telephone}</p>
      <p><strong>Company Size:</strong> ${formData.companySize}</p>
      <p><strong>Message:</strong><br/>${formData.message}</p>
    `
  };

  try {
    const response = await   globalThis.fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: {
        'accept': 'application/json',
        'api-key': brevoApiKey,
        'content-type': 'application/json',
      },
      body: JSON.stringify(data),
    });

    if (!response.ok) throw new Error(`Email sending failed: ${response.statusText}`);

    globalThis.localStorage.setItem('enterprise_signed_up', 'true');
    router.push('/enterprise');
  } catch (error) {
     globalThis. console.error('Error sending email:', error);
     globalThis. alert('Failed to send contact form. Please try again later.');
  }
}
