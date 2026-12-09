class Invoice {
  final String id;
  final String stripeInvoiceId;
  final String customerId;
  final String? subscriptionId;
  final String status;
  final int amountDue;
  final int amountPaid;
  final String currency;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final DateTime? dueDate;
  final DateTime? paidAt;
  final String? hostedInvoiceUrl;
  final String? invoicePdf;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  Invoice({
    required this.id,
    required this.stripeInvoiceId,
    required this.customerId,
    this.subscriptionId,
    required this.status,
    required this.amountDue,
    this.amountPaid = 0,
    required this.currency,
    this.periodStart,
    this.periodEnd,
    this.dueDate,
    this.paidAt,
    this.hostedInvoiceUrl,
    this.invoicePdf,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory Invoice.fromJson(Map<String, dynamic> json) => Invoice(
    id: json['id'],
    stripeInvoiceId: json['stripe_invoice_id'],
    customerId: json['customer_id'],
    subscriptionId: json['subscription_id'],
    status: json['status'],
    amountDue: json['amount_due'],
    amountPaid: json['amount_paid'] ?? 0,
    currency: json['currency'],
    periodStart: json['period_start'] != null
        ? DateTime.parse(json['period_start'])
        : null,
    periodEnd: json['period_end'] != null
        ? DateTime.parse(json['period_end'])
        : null,
    dueDate: json['due_date'] != null ? DateTime.parse(json['due_date']) : null,
    paidAt: json['paid_at'] != null ? DateTime.parse(json['paid_at']) : null,
    hostedInvoiceUrl: json['hosted_invoice_url'],
    invoicePdf: json['invoice_pdf'],
    metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    createdAt: DateTime.parse(json['created_at']),
    updatedAt: DateTime.parse(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'stripe_invoice_id': stripeInvoiceId,
    'customer_id': customerId,
    'subscription_id': subscriptionId,
    'status': status,
    'amount_due': amountDue,
    'amount_paid': amountPaid,
    'currency': currency,
    'period_start': periodStart?.toIso8601String(),
    'period_end': periodEnd?.toIso8601String(),
    'due_date': dueDate?.toIso8601String(),
    'paid_at': paidAt?.toIso8601String(),
    'hosted_invoice_url': hostedInvoiceUrl,
    'invoice_pdf': invoicePdf,
    'metadata': metadata,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
