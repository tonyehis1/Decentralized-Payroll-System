import { describe, it, expect, beforeEach, vi } from 'vitest'

// Mock Clarity contract interactions
class MockPayrollContract {
  constructor() {
    this.reset()
  }

  reset() {
    this.companyName = ""
    this.totalEmployees = 0
    this.currentPayrollPeriod = 1
    this.payrollCounter = 0
    this.employees = new Map()
    this.employeeAddresses = new Map()
    this.payrollHistory = new Map()
    this.periods = new Map()
    this.contractBalance = 0
    this.owner = "SP1HTBVD3JG9C05J7HBJTHGR0GGW7KX17ECQFQE81"
    this.txSender = this.owner
  }

  initializeCompany(name) {
    if (this.txSender !== this.owner) throw new Error("err-owner-only")
    if (this.companyName !== "") throw new Error("err-already-exists")
    this.companyName = name
    return { ok: true }
  }

  addEmployee(wallet, name, position, salary) {
    if (this.txSender !== this.owner) throw new Error("err-owner-only")
    if (salary <= 0) throw new Error("err-invalid-amount")
    if (this.employeeAddresses.has(wallet)) throw new Error("err-already-exists")

    const employeeId = this.totalEmployees + 1
    const employee = {
      walletAddress: wallet,
      name,
      position,
      salaryPerPeriod: salary,
      isActive: true,
      lastPaymentPeriod: 0,
      totalPaymentsReceived: 0
    }

    this.employees.set(employeeId, employee)
    this.employeeAddresses.set(wallet, employeeId)
    this.totalEmployees = employeeId

    return { ok: employeeId }
  }

  startNewPayrollPeriod(periodName) {
    if (this.txSender !== this.owner) throw new Error("err-owner-only")
    
    // Close current period
    if (this.periods.has(this.currentPayrollPeriod)) {
      const currentPeriod = this.periods.get(this.currentPayrollPeriod)
      this.periods.set(this.currentPayrollPeriod, { ...currentPeriod, isActive: false })
    }

    // Create new period
    const newPeriod = this.currentPayrollPeriod + 1
    this.periods.set(newPeriod, {
      periodName,
      isActive: true,
      employeesProcessed: 0,
      totalAllocated: 0
    })

    this.currentPayrollPeriod = newPeriod
    return { ok: newPeriod }
  }

  fundPayroll(amount) {
    if (this.txSender !== this.owner) throw new Error("err-owner-only")
    if (amount <= 0) throw new Error("err-invalid-amount")
    this.contractBalance += amount
    return { ok: true }
  }

  processPayroll(employeeId) {
    if (this.txSender !== this.owner) throw new Error("err-owner-only")
    
    const employee = this.employees.get(employeeId)
    if (!employee) throw new Error("err-not-found")
    if (!employee.isActive) throw new Error("err-not-found")
    
    const currentPeriod = this.currentPayrollPeriod
    if (employee.lastPaymentPeriod >= currentPeriod) throw new Error("err-already-paid")

    const period = this.periods.get(currentPeriod)
    if (!period || !period.isActive) throw new Error("err-invalid-period")

    if (this.contractBalance < employee.salaryPerPeriod) throw new Error("err-insufficient-funds")

    // Process payment
    this.contractBalance -= employee.salaryPerPeriod
    this.payrollCounter += 1

    // Update employee
    employee.lastPaymentPeriod = currentPeriod
    employee.totalPaymentsReceived += 1
    this.employees.set(employeeId, employee)

    // Record payment
    const historyKey = `${employeeId}-${currentPeriod}`
    this.payrollHistory.set(historyKey, {
      amountPaid: employee.salaryPerPeriod,
      paymentCounter: this.payrollCounter,
      paymentHash: `hash_${employeeId}_${employee.salaryPerPeriod}`
    })

    // Update period
    period.employeesProcessed += 1
    period.totalAllocated += employee.salaryPerPeriod
    this.periods.set(currentPeriod, period)

    return { ok: employee.salaryPerPeriod }
  }

  getEmployeeInfo(employeeId) {
    return this.employees.get(employeeId) || null
  }

  getCompanyInfo() {
    return {
      name: this.companyName,
      totalEmployees: this.totalEmployees,
      currentPeriod: this.currentPayrollPeriod,
      contractBalance: this.contractBalance,
      owner: this.owner,
      payrollCounter: this.payrollCounter
    }
  }

  isPaymentDue(employeeId) {
    const employee = this.employees.get(employeeId)
    if (!employee) return false
    return employee.isActive && employee.lastPaymentPeriod < this.currentPayrollPeriod
  }
}

describe('Decentralized Payroll System', () => {
  let contract

  beforeEach(() => {
    contract = new MockPayrollContract()
  })

  describe('Company Initialization', () => {
    it('should initialize company successfully', () => {
      const result = contract.initializeCompany("Tech Corp")
      expect(result.ok).toBe(true)
      expect(contract.getCompanyInfo().name).toBe("Tech Corp")
    })

    it('should not allow non-owner to initialize company', () => {
      contract.txSender = "SP2DIFFERENT_ADDRESS"
      expect(() => contract.initializeCompany("Tech Corp")).toThrow("err-owner-only")
    })

    it('should not allow double initialization', () => {
      contract.initializeCompany("Tech Corp")
      expect(() => contract.initializeCompany("Another Corp")).toThrow("err-already-exists")
    })
  })

  describe('Employee Management', () => {
    beforeEach(() => {
      contract.initializeCompany("Tech Corp")
    })

    it('should add employee successfully', () => {
      const wallet = "SP1ABC123DEF456GHI789JKL"
      const result = contract.addEmployee(wallet, "John Doe", "Developer", 5000)
      
      expect(result.ok).toBe(1)
      expect(contract.getCompanyInfo().totalEmployees).toBe(1)
      
      const employee = contract.getEmployeeInfo(1)
      expect(employee.name).toBe("John Doe")
      expect(employee.position).toBe("Developer")
      expect(employee.salaryPerPeriod).toBe(5000)
      expect(employee.isActive).toBe(true)
    })

    it('should not allow duplicate wallet addresses', () => {
      const wallet = "SP1ABC123DEF456GHI789JKL"
      contract.addEmployee(wallet, "John Doe", "Developer", 5000)
      
      expect(() => contract.addEmployee(wallet, "Jane Doe", "Designer", 4500))
        .toThrow("err-already-exists")
    })

    it('should not allow invalid salary amounts', () => {
      const wallet = "SP1ABC123DEF456GHI789JKL"
      expect(() => contract.addEmployee(wallet, "John Doe", "Developer", 0))
        .toThrow("err-invalid-amount")
    })
  })

  describe('Payroll Processing', () => {
    beforeEach(() => {
      contract.initializeCompany("Tech Corp")
      contract.addEmployee("SP1EMPLOYEE1", "Alice", "Developer", 5000)
      contract.addEmployee("SP1EMPLOYEE2", "Bob", "Designer", 4000)
      contract.startNewPayrollPeriod("January 2025")
      contract.fundPayroll(20000)
    })

    it('should process payroll successfully', () => {
      const result = contract.processPayroll(1)
      
      expect(result.ok).toBe(5000)
      expect(contract.getCompanyInfo().contractBalance).toBe(15000)
      
      const employee = contract.getEmployeeInfo(1)
      expect(employee.lastPaymentPeriod).toBe(2) // Started period 2
      expect(employee.totalPaymentsReceived).toBe(1)
    })

    it('should prevent double payment in same period', () => {
      contract.processPayroll(1)
      expect(() => contract.processPayroll(1)).toThrow("err-already-paid")
    })

    it('should check for sufficient funds', () => {
      contract.contractBalance = 1000 // Less than salary
      expect(() => contract.processPayroll(1)).toThrow("err-insufficient-funds")
    })

    it('should track payment history', () => {
      contract.processPayroll(1)
      
      const historyKey = "1-2"
      const payment = contract.payrollHistory.get(historyKey)
      expect(payment.amountPaid).toBe(5000)
      expect(payment.paymentCounter).toBe(1)
    })
  })

  describe('Period Management', () => {
    beforeEach(() => {
      contract.initializeCompany("Tech Corp")
    })

    it('should start new payroll period', () => {
      const result = contract.startNewPayrollPeriod("February 2025")
      
      expect(result.ok).toBe(2)
      expect(contract.currentPayrollPeriod).toBe(2)
      
      const period = contract.periods.get(2)
      expect(period.periodName).toBe("February 2025")
      expect(period.isActive).toBe(true)
    })

    it('should close previous period when starting new one', () => {
      contract.periods.set(1, { periodName: "January", isActive: true })
      contract.startNewPayrollPeriod("February 2025")
      
      const oldPeriod = contract.periods.get(1)
      expect(oldPeriod.isActive).toBe(false)
    })
  })

  describe('Payment Due Status', () => {
    beforeEach(() => {
      contract.initializeCompany("Tech Corp")
      contract.addEmployee("SP1EMPLOYEE1", "Alice", "Developer", 5000)
    })

    it('should show payment due for new employee', () => {
      expect(contract.isPaymentDue(1)).toBe(true)
    })

    it('should show payment not due after payment in current period', () => {
      contract.startNewPayrollPeriod("January 2025")
      contract.fundPayroll(10000)
      contract.processPayroll(1)
      
      expect(contract.isPaymentDue(1)).toBe(false)
    })

    it('should show payment due in new period', () => {
      contract.startNewPayrollPeriod("January 2025")
      contract.fundPayroll(10000)
      contract.processPayroll(1)
      
      contract.startNewPayrollPeriod("February 2025")
      expect(contract.isPaymentDue(1)).toBe(true)
    })
  })
})