;; Decentralized Payroll System
;; A smart contract for managing employee payroll on the blockchain

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-already-paid (err u106))
(define-constant err-invalid-period (err u107))

;; Data Variables
(define-data-var company-name (string-ascii 50) "")
(define-data-var total-employees uint u0)
(define-data-var current-payroll-period uint u1)
(define-data-var payroll-counter uint u0)

;; Data Maps
(define-map employees 
  { employee-id: uint }
  {
    wallet-address: principal,
    name: (string-ascii 50),
    position: (string-ascii 30),
    salary-per-period: uint,
    is-active: bool,
    last-payment-period: uint,
    total-payments-received: uint
  }
)

(define-map employee-addresses
  { wallet-address: principal }
  { employee-id: uint }
)

(define-map payroll-history
  { employee-id: uint, period: uint }
  {
    amount-paid: uint,
    payment-counter: uint,
    payment-hash: (buff 32)
  }
)

(define-map period-summary
  { period: uint }
  { 
    total-employees-paid: uint,
    total-amount-paid: uint,
    period-status: (string-ascii 10)
  }
)

(define-map payroll-periods
  { period: uint }
  {
    period-name: (string-ascii 30),
    is-active: bool,
    employees-processed: uint,
    total-allocated: uint
  }
)

;; Authorization functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-employee (wallet principal))
  (is-some (map-get? employee-addresses { wallet-address: wallet }))
)

;; Company setup functions
(define-public (initialize-company (name (string-ascii 50)))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-eq (var-get company-name) "") err-already-exists)
    (var-set company-name name)
    (ok true)
  )
)

;; Period management functions
(define-public (start-new-payroll-period (period-name (string-ascii 30)))
  (let
    (
      (new-period (+ (var-get current-payroll-period) u1))
    )
    (begin
      (asserts! (is-contract-owner) err-owner-only)
      
      ;; Close current period
      (match (map-get? payroll-periods { period: (var-get current-payroll-period) })
        current-period-data
          (map-set payroll-periods
            { period: (var-get current-payroll-period) }
            (merge current-period-data { is-active: false }))
        true
      )
      
      ;; Create new period
      (map-set payroll-periods
        { period: new-period }
        {
          period-name: period-name,
          is-active: true,
          employees-processed: u0,
          total-allocated: u0
        }
      )
      
      (var-set current-payroll-period new-period)
      (ok new-period)
    )
  )
)

;; Employee management functions
(define-public (add-employee 
  (wallet principal) 
  (name (string-ascii 50)) 
  (position (string-ascii 30)) 
  (salary uint))
  (let 
    (
      (new-employee-id (+ (var-get total-employees) u1))
    )
    (begin
      (asserts! (is-contract-owner) err-owner-only)
      (asserts! (> salary u0) err-invalid-amount)
      (asserts! (is-none (map-get? employee-addresses { wallet-address: wallet })) err-already-exists)
      
      ;; Add employee record
      (map-set employees 
        { employee-id: new-employee-id }
        {
          wallet-address: wallet,
          name: name,
          position: position,
          salary-per-period: salary,
          is-active: true,
          last-payment-period: u0,
          total-payments-received: u0
        }
      )
      
      ;; Map wallet address to employee ID
      (map-set employee-addresses 
        { wallet-address: wallet }
        { employee-id: new-employee-id }
      )
      
      ;; Update total employees count
      (var-set total-employees new-employee-id)
      
      (ok new-employee-id)
    )
  )
)

(define-public (update-employee-salary (employee-id uint) (new-salary uint))
  (let
    (
      (employee-data (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
    )
    (begin
      (asserts! (is-contract-owner) err-owner-only)
      (asserts! (> new-salary u0) err-invalid-amount)
      (asserts! (get is-active employee-data) err-not-found)
      
      (map-set employees 
        { employee-id: employee-id }
        (merge employee-data { salary-per-period: new-salary })
      )
      
      (ok true)
    )
  )
)

(define-public (deactivate-employee (employee-id uint))
  (let
    (
      (employee-data (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
    )
    (begin
      (asserts! (is-contract-owner) err-owner-only)
      (asserts! (get is-active employee-data) err-not-found)
      
      (map-set employees 
        { employee-id: employee-id }
        (merge employee-data { is-active: false })
      )
      
      (ok true)
    )
  )
)

;; Payroll functions
(define-public (process-payroll (employee-id uint))
  (let
    (
      (employee-data (unwrap! (map-get? employees { employee-id: employee-id }) err-not-found))
      (current-period (var-get current-payroll-period))
      (last-payment-period (get last-payment-period employee-data))
      (salary (get salary-per-period employee-data))
      (employee-wallet (get wallet-address employee-data))
      (payment-counter (+ (var-get payroll-counter) u1))
    )
    (begin
      (asserts! (is-contract-owner) err-owner-only)
      (asserts! (get is-active employee-data) err-not-found)
      
      ;; Check if employee hasn't been paid this period
      (asserts! (< last-payment-period current-period) err-already-paid)
      
      ;; Check if current period is active
      (match (map-get? payroll-periods { period: current-period })
        period-data (asserts! (get is-active period-data) err-invalid-period)
        (asserts! false err-invalid-period)
      )
      
      ;; Check contract balance
      (asserts! (>= (stx-get-balance (as-contract tx-sender)) salary) err-insufficient-funds)
      
      ;; Transfer salary to employee
      (try! (as-contract (stx-transfer? salary tx-sender employee-wallet)))
      
      ;; Update payroll counter
      (var-set payroll-counter payment-counter)
      
      ;; Update employee's last payment period and total payments
      (map-set employees 
        { employee-id: employee-id }
        (merge employee-data 
          { 
            last-payment-period: current-period,
            total-payments-received: (+ (get total-payments-received employee-data) u1)
          }
        )
      )
      
      ;; Record payment in history
      (map-set payroll-history
        { employee-id: employee-id, period: current-period }
        {
          amount-paid: salary,
          payment-counter: payment-counter,
          payment-hash: (keccak256 (concat 
            (unwrap-panic (to-consensus-buff? employee-id))
            (unwrap-panic (to-consensus-buff? salary))
          ))
        }
      )
      
      ;; Update period summary
      (let
        (
          (period-data (unwrap-panic (map-get? payroll-periods { period: current-period })))
        )
        (map-set payroll-periods
          { period: current-period }
          (merge period-data 
            { 
              employees-processed: (+ (get employees-processed period-data) u1),
              total-allocated: (+ (get total-allocated period-data) salary)
            }
          )
        )
      )
      
      ;; Update period summary tracking
      (let
        (
          (summary-data (default-to 
            { total-employees-paid: u0, total-amount-paid: u0, period-status: "active" } 
            (map-get? period-summary { period: current-period })
          ))
        )
        (map-set period-summary
          { period: current-period }
          {
            total-employees-paid: (+ (get total-employees-paid summary-data) u1),
            total-amount-paid: (+ (get total-amount-paid summary-data) salary),
            period-status: "active"
          }
        )
      )
      
      (ok salary)
    )
  )
)

(define-public (batch-process-payroll (employee-ids (list 20 uint)))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map process-single-payroll employee-ids))
  )
)

(define-private (process-single-payroll (employee-id uint))
  (match (process-payroll employee-id)
    success success
    error u0
  )
)

;; Fund the contract
(define-public (fund-payroll (amount uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-amount)
    (stx-transfer? amount tx-sender (as-contract tx-sender))
  )
)

;; Emergency withdrawal
(define-public (emergency-withdraw (amount uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= amount (stx-get-balance (as-contract tx-sender))) err-insufficient-funds)
    (as-contract (stx-transfer? amount tx-sender contract-owner))
  )
)

;; Close current payroll period
(define-public (close-payroll-period)
  (let
    (
      (current-period (var-get current-payroll-period))
    )
    (begin
      (asserts! (is-contract-owner) err-owner-only)
      
      ;; Update period status
      (match (map-get? payroll-periods { period: current-period })
        period-data
          (map-set payroll-periods
            { period: current-period }
            (merge period-data { is-active: false }))
        (asserts! false err-invalid-period)
      )
      
      ;; Update summary
      (match (map-get? period-summary { period: current-period })
        summary-data
          (map-set period-summary
            { period: current-period }
            (merge summary-data { period-status: "closed" }))
        true
      )
      
      (ok current-period)
    )
  )
)

;; Read-only functions
(define-read-only (get-employee-info (employee-id uint))
  (map-get? employees { employee-id: employee-id })
)

(define-read-only (get-employee-by-wallet (wallet principal))
  (match (map-get? employee-addresses { wallet-address: wallet })
    employee-record (get-employee-info (get employee-id employee-record))
    none
  )
)

(define-read-only (get-payment-history (employee-id uint) (period uint))
  (map-get? payroll-history { employee-id: employee-id, period: period })
)

(define-read-only (get-company-info)
  {
    name: (var-get company-name),
    total-employees: (var-get total-employees),
    current-period: (var-get current-payroll-period),
    contract-balance: (stx-get-balance (as-contract tx-sender)),
    owner: contract-owner,
    payroll-counter: (var-get payroll-counter)
  }
)

(define-read-only (get-current-period)
  (var-get current-payroll-period)
)

(define-read-only (is-payment-due (employee-id uint))
  (match (get-employee-info employee-id)
    employee-data 
      (let
        (
          (last-payment-period (get last-payment-period employee-data))
          (current-period (var-get current-payroll-period))
        )
        (and 
          (get is-active employee-data)
          (< last-payment-period current-period)
        )
      )
    false
  )
)

(define-read-only (get-period-info (period uint))
  (map-get? payroll-periods { period: period })
)

(define-read-only (get-period-summary (period uint))
  (map-get? period-summary { period: period })
)

;; Helper functions
(define-read-only (calculate-pending-payroll)
  (fold calculate-employee-pending-salary (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20) u0)
)

(define-private (calculate-employee-pending-salary (employee-id uint) (total uint))
  (match (get-employee-info employee-id)
    employee-data 
      (if (and 
            (get is-active employee-data)
            (is-payment-due employee-id)
          )
        (+ total (get salary-per-period employee-data))
        total
      )
    total
  )
)

(define-read-only (get-employee-payment-status (employee-id uint))
  (match (get-employee-info employee-id)
    employee-data
      (some {
        employee-id: employee-id,
        is-active: (get is-active employee-data),
        last-payment-period: (get last-payment-period employee-data),
        current-period: (var-get current-payroll-period),
        payment-due: (is-payment-due employee-id),
        total-payments: (get total-payments-received employee-data)
      })
    none
  )
)